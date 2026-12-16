;;; xcommander-debug.el --- Debug Swift programs with lldb-dap  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Xcode ships lldb-dap, a debugger that speaks the Debug Adapter
;; Protocol.  This file finds it and teaches dap-mode to use it.
;; Support for dape, which comes with less setup, will follow.

;;; Code:

(require 'xcommander-core)
(require 'xcommander-project)
(require 'xcommander-spm)
(require 'xcommander-xcode)
(require 'seq)

(defun xcommander-lldb-dap-executable ()
  "Return the lldb-dap of the selected Xcode, or nil.
Older Xcodes call it lldb-vscode."
  (seq-some (lambda (name)
              (with-temp-buffer
                (when (zerop (call-process "xcrun" nil '(t nil) nil
                                           "--find" name))
                  (let ((path (string-trim (buffer-string))))
                    (and (file-executable-p path) path)))))
            '("lldb-dap" "lldb-vscode")))

(defvar dap-lldb-debug-program)
(declare-function dap-register-debug-template "ext:dap-mode")

;;;###autoload
(defun xcommander-dap-mode-setup ()
  "Teach dap-mode to debug Swift packages and macOS apps with lldb-dap.
Call it once dap-mode is loaded, for example:

  (with-eval-after-load \\='dap-mode (xcommander-dap-mode-setup))

Then pick one of the \"Swift\" templates with `dap-debug'."
  (require 'dap-lldb)
  (setq dap-lldb-debug-program
        (list (or (xcommander-lldb-dap-executable)
                  (user-error "Can't find lldb-dap; is Xcode installed?"))))
  (dap-register-debug-template
   "Swift Package: Debug Executable"
   (list :type "lldb"
         :request "launch"
         :name "Swift Package: Debug Executable"
         :program (lambda ()
                    (if-let* ((root (xcommander-spm-root)))
                        (xcommander-spm-executable-path
                         root (xcommander-spm-read-executable root))
                      (read-file-name "Executable: ")))
         :cwd (lambda () (or (xcommander-spm-root) default-directory))
         :args []))
  (dap-register-debug-template
   "Swift macOS: Debug App"
   (list :type "lldb"
         :request "launch"
         :name "Swift macOS: Debug App"
         :program (lambda ()
                    (or (when-let* ((root (xcommander-xcode-root))
                                    (app (xcommander-macos-built-app root)))
                          (xcommander-app-executable app))
                        (read-file-name "App executable: ")))
         :cwd (lambda () (or (xcommander-xcode-root) default-directory))
         :args [])))

(provide 'xcommander-debug)
;;; xcommander-debug.el ends here
