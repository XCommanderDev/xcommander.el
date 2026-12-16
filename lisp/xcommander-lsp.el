;;; xcommander-lsp.el --- Set up SourceKit-LSP  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; SourceKit-LSP, Apple's language server for Swift, comes with Xcode.
;; This file points lsp-mode or Eglot at it.
;;
;; SourceKit-LSP understands Swift packages on its own.  For an Xcode
;; project it needs a buildServer.json, which xcode-build-server writes
;; (brew install xcode-build-server).  It tells SourceKit-LSP how Xcode
;; builds each file, and where Xcode keeps its index.

;;; Code:

(require 'xcommander-core)
(require 'xcommander-project)
(require 'xcommander-xcode)

(defcustom xcommander-build-server-program "xcode-build-server"
  "The xcode-build-server program, which writes buildServer.json."
  :type 'string
  :group 'xcommander)

;;;; Language servers

(defun xcommander-sourcekit-lsp-executable ()
  "Return the SourceKit-LSP of the selected Xcode, or nil."
  (xcommander--process-output "xcrun" "--find" "sourcekit-lsp"))

(defvar lsp-sourcekit-executable)
(defvar eglot-server-programs)

;;;###autoload
(defun xcommander-lsp-mode-setup ()
  "Make lsp-mode use the SourceKit-LSP of the selected Xcode.
A toolchain from swift.org may put another sourcekit-lsp first on the
PATH.  Call it once lsp-sourcekit is loaded, for example:

  (with-eval-after-load \\='lsp-sourcekit (xcommander-lsp-mode-setup))"
  (setq lsp-sourcekit-executable
        (or (xcommander-sourcekit-lsp-executable)
            (user-error "Can't find sourcekit-lsp; is Xcode installed?"))))

;;;###autoload
(defun xcommander-eglot-setup ()
  "Make Eglot use the SourceKit-LSP of the selected Xcode for Swift.
Call it once Eglot is loaded, for example:

  (with-eval-after-load \\='eglot (xcommander-eglot-setup))"
  (add-to-list 'eglot-server-programs
               '((swift-mode swift-ts-mode) "xcrun" "sourcekit-lsp")))

;;;; buildServer.json

(defun xcommander-build-server--process-name (root)
  "Return the name of the process writing ROOT's buildServer.json."
  (format "xcode-build-server<%s>" root))

(defun xcommander-build-server-write (root &optional on-success)
  "Write ROOT's buildServer.json with xcode-build-server, in the background.
Call ON-SUCCESS with no arguments once it's written.  Do nothing when
it's being written already."
  (unless (executable-find xcommander-build-server-program)
    (user-error "Can't find %s; install it with `brew install xcode-build-server'"
                xcommander-build-server-program))
  (let ((name (xcommander-build-server--process-name root))
        (default-directory root))
    (unless (get-process name)
      (message "Writing buildServer.json for %s..."
               (file-name-nondirectory (directory-file-name root)))
      (make-process
       :name name
       :buffer (get-buffer-create " *xcommander build server*")
       :command (append (list xcommander-build-server-program "config")
                        (xcommander-xcode-selector-args root))
       :noquery t
       :sentinel
       (lambda (process _event)
         (unless (process-live-p process)
           (if (zerop (process-exit-status process))
               (progn
                 (message "Wrote %s" (expand-file-name "buildServer.json" root))
                 (when on-success (funcall on-success)))
             (message "xcode-build-server failed; see the %s buffer"
                      (buffer-name (process-buffer process))))))))))

;;;###autoload
(defun xcommander-build-server-regenerate ()
  "Write the current Xcode project's buildServer.json again.
Then restart its language servers, so SourceKit-LSP reads it.  Useful
after changing schemes, or moving DerivedData."
  (interactive)
  (let ((root (xcommander-xcode--root)))
    (xcommander-build-server-write
     root (lambda () (xcommander--restart-language-servers root)))))

;;;###autoload
(defun xcommander-build-server-ensure ()
  "Write buildServer.json for the current Xcode project if it has none.
Do nothing in a Swift package, which SourceKit-LSP understands, or
when xcode-build-server isn't installed.  Made for `swift-mode-hook':

  (add-hook \\='swift-mode-hook #\\='xcommander-build-server-ensure)"
  (when (and (eq (xcommander-project-type) 'xcode)
             (executable-find xcommander-build-server-program))
    (let ((root (xcommander-xcode-root)))
      (unless (file-exists-p (expand-file-name "buildServer.json" root))
        ;; From a hook, an error would stop the file from opening.
        (with-demoted-errors "XCommander: %S"
          (xcommander-build-server-write
           root (lambda () (xcommander--restart-language-servers root))))))))

(provide 'xcommander-lsp)
;;; xcommander-lsp.el ends here
