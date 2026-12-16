;;; xcommander-core.el --- Shared helpers for XCommander  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; What every other part of XCommander uses: the customization group,
;; building shell commands, running them in a compilation buffer, and
;; restarting language servers after a build.

;;; Code:

(require 'cl-lib)
(require 'compile)
(require 'subr-x)

(defgroup xcommander nil
  "Swift development with Swift packages and Xcode projects."
  :group 'tools
  :prefix "xcommander-"
  :link '(url-link "https://github.com/XCommanderDev/xcommander.el"))

(defcustom xcommander-restart-language-server t
  "When non-nil, restart the project's language servers after a build.
SourceKit-LSP reads the index Xcode writes while building; a restart
makes it see new modules and symbols right away."
  :type 'boolean
  :group 'xcommander)

(defun xcommander--shell-command (&rest args)
  "Join ARGS into one shell command, quoting each argument.
ARGS may contain lists, which are spliced in, and nils, which are
skipped.  That makes optional arguments easy to write."
  (mapconcat #'shell-quote-argument (flatten-tree args) " "))

(defun xcommander--and-then (&rest commands)
  "Join shell COMMANDS so each one runs only if the previous one succeeded.
A nil in COMMANDS is skipped."
  (string-join (delq nil commands) " && "))

(defun xcommander--process-output (program &rest args)
  "Run PROGRAM with ARGS and return what it printed, trimmed.
Return nil when PROGRAM fails.  What it prints on standard error is
thrown away."
  (with-temp-buffer
    (when (eq 0 (apply #'call-process program nil '(t nil) nil args))
      (string-trim (buffer-string)))))

(defun xcommander--process-json (program &rest args)
  "Run PROGRAM with ARGS and parse the JSON it prints.
Objects become alists and arrays lists.  Return nil when PROGRAM fails
or prints something that isn't JSON."
  (with-temp-buffer
    (when (eq 0 (apply #'call-process program nil '(t nil) nil args))
      (goto-char (point-min))
      (ignore-errors
        (json-parse-buffer :object-type 'alist :array-type 'list
                           :null-object nil)))))

(defun xcommander--compile (directory command &optional on-success)
  "Run shell COMMAND from DIRECTORY in a compilation buffer.
When ON-SUCCESS is non-nil, call it with no arguments once COMMAND
finishes successfully.  Return the compilation buffer."
  (let* ((default-directory (file-name-as-directory directory))
         (buffer (compile command)))
    (when on-success
      ;; A buffer-local hook, so it only fires for this compilation.
      ;; Recompiling with `g' resets the buffer and drops it, which is
      ;; what we want: `g' repeats the command, not what came after.
      (with-current-buffer buffer
        (add-hook 'compilation-finish-functions
                  (lambda (_buffer status)
                    (when (string-prefix-p "finished" status)
                      (funcall on-success)))
                  nil 'local)))
    buffer))

(declare-function lsp-workspaces "ext:lsp-mode")
(declare-function lsp-workspace-restart "ext:lsp-mode")
(declare-function eglot-current-server "ext:eglot")
(declare-function eglot-reconnect "ext:eglot")
(defvar eglot--managed-mode)

(defun xcommander--restart-language-servers (root)
  "Restart the language servers of the buffers visiting files under ROOT.
Works with both lsp-mode and Eglot.  Does nothing when
`xcommander-restart-language-server' is nil."
  (when xcommander-restart-language-server
    (let (workspaces servers)
      (dolist (buffer (buffer-list))
        (with-current-buffer buffer
          (when (and buffer-file-name
                     (file-in-directory-p buffer-file-name root))
            (when (bound-and-true-p lsp-mode)
              (dolist (workspace (lsp-workspaces))
                (cl-pushnew workspace workspaces)))
            (when (bound-and-true-p eglot--managed-mode)
              (when-let* ((server (eglot-current-server)))
                (cl-pushnew server servers))))))
      (dolist (workspace workspaces)
        (with-demoted-errors "XCommander: couldn't restart lsp-mode: %S"
          (lsp-workspace-restart workspace)))
      (dolist (server servers)
        (with-demoted-errors "XCommander: couldn't restart Eglot: %S"
          (eglot-reconnect server))))))

(provide 'xcommander-core)
;;; xcommander-core.el ends here
