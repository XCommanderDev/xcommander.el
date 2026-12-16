;;; xcommander-spm.el --- Build, test and run Swift packages  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Commands for Swift packages, driven by the `swift' command line.

;;; Code:

(require 'xcommander-core)
(require 'xcommander-project)

(defun xcommander-spm--root ()
  "Return the root of the current Swift package, or signal a user error."
  (or (xcommander-spm-root)
      (user-error "Not inside a Swift package (no Package.swift found)")))

;;;###autoload
(defun xcommander-spm-build (&optional clean)
  "Build the current Swift package with `swift build'.
With a prefix argument CLEAN, run `swift package clean' first."
  (interactive "P")
  (let ((root (xcommander-spm--root)))
    (xcommander--compile
     root
     (xcommander--and-then (and clean "swift package clean")
                           "swift build")
     (lambda () (xcommander--restart-language-servers root)))))

;;;###autoload
(defun xcommander-spm-test (&optional filter)
  "Run the current Swift package's tests with `swift test'.
With a prefix argument, ask for a FILTER, such as MyTests/testFoo."
  (interactive
   (list (and current-prefix-arg
              (read-string "Test filter (e.g. MyTests/testFoo): "))))
  (xcommander--compile
   (xcommander-spm--root)
   (concat
    ;; Swift Testing prints SF Symbols when the SF Pro font is
    ;; installed, and Emacs fonts rarely have them.  Ask for plain
    ;; Unicode symbols.  The variable is part of the command, not the
    ;; process environment, so `recompile' keeps it.  `env' rather
    ;; than a VAR=value prefix works whatever `shell-file-name' is.
    "env SWT_SF_SYMBOLS_ENABLED=0 "
    (xcommander--shell-command
     "swift" "test"
     (and filter (not (string-empty-p filter)) (list "--filter" filter))))))

;;;###autoload
(defun xcommander-spm-run (&optional product)
  "Run the current Swift package with `swift run'.
With a prefix argument, choose which executable PRODUCT to run."
  (interactive
   (list (and current-prefix-arg
              (xcommander-spm-read-executable (xcommander-spm--root)))))
  (xcommander--compile
   (xcommander-spm--root)
   (xcommander--shell-command "swift" "run" product)))

;;;###autoload
(defun xcommander-spm-clean ()
  "Delete the current Swift package's build products."
  (interactive)
  (xcommander--compile (xcommander-spm--root) "swift package clean"))

;;;; Executables

(defun xcommander-spm-executables-in-manifest (manifest)
  "Return the names of the executables in MANIFEST.
MANIFEST is the parsed output of `swift package dump-package'.
Products declared as executables come first.  A package that declares
no executable product still builds one per executable target, so fall
back on those."
  (or (cl-loop for product in (alist-get 'products manifest)
               for type = (alist-get 'type product)
               ;; An executable product's type is {"executable": null}.
               when (and (consp type) (assq 'executable type))
               collect (alist-get 'name product))
      (cl-loop for target in (alist-get 'targets manifest)
               when (equal (alist-get 'type target) "executable")
               collect (alist-get 'name target))))

(defun xcommander-spm-executables (root)
  "Return the names of the executables of the Swift package at ROOT."
  (let ((default-directory root))
    (with-temp-buffer
      (unless (zerop (call-process "swift" nil '(t nil) nil
                                   "package" "dump-package"))
        (user-error "`swift package dump-package' failed in %s" root))
      (goto-char (point-min))
      (xcommander-spm-executables-in-manifest
       (json-parse-buffer :object-type 'alist :array-type 'list
                          :null-object nil)))))

(defun xcommander-spm-read-executable (root)
  "Ask for one of the executables of the Swift package at ROOT.
Don't ask when there is only one."
  (pcase (xcommander-spm-executables root)
    ('() (user-error "This package has no executable"))
    (`(,name) name)
    (names (completing-read "Executable: " names nil t))))

(defun xcommander-spm-executable-path (root name)
  "Return where `swift build' puts executable NAME of the package at ROOT."
  (expand-file-name (concat ".build/debug/" name) root))

(provide 'xcommander-spm)
;;; xcommander-spm.el ends here
