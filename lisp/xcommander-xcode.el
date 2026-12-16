;;; xcommander-xcode.el --- Build and run Xcode projects  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Commands for Xcode projects, driven by xcodebuild.  Only macOS apps
;; for now; iOS and the simulators come next.

;;; Code:

(require 'xcommander-core)
(require 'xcommander-project)
(require 'seq)

(defcustom xcommander-configuration "Debug"
  "The build configuration xcodebuild uses."
  :type '(choice (const "Debug") (const "Release") string)
  :group 'xcommander)

(defun xcommander-xcode--root ()
  "Return the root of the current Xcode project, or signal a user error."
  (or (xcommander-xcode-root)
      (user-error "Not inside an Xcode project (no .xcworkspace or .xcodeproj found)")))

(defun xcommander-xcode--resolve-args (selector)
  "Return the arguments `xcodebuild -resolvePackageDependencies' needs.
SELECTOR comes from `xcommander-xcode-selector-args'.  Resolving takes a
scheme but not a target, so keep only the project when there's a target."
  (if (member "-target" selector)
      (seq-take selector 2)
    selector))

(defun xcommander-macos--build-command (root &optional clean)
  "Return the shell command that builds ROOT's macOS app.
It resolves Swift package dependencies first.  When CLEAN is non-nil,
clean before building."
  (let ((selector (xcommander-xcode-selector-args root)))
    (xcommander--and-then
     (xcommander--shell-command
      "xcodebuild" "-resolvePackageDependencies"
      (xcommander-xcode--resolve-args selector))
     (xcommander--shell-command
      "xcodebuild" selector
      "-configuration" xcommander-configuration "-sdk" "macosx"
      ;; Write the index SourceKit-LSP reads.
      "COMPILER_INDEX_STORE_ENABLE=YES"
      (and clean "clean") "build"))))

;;;###autoload
(defun xcommander-macos-build (&optional clean)
  "Build the current Xcode project's macOS app.
With a prefix argument CLEAN, clean first."
  (interactive "P")
  (let ((root (xcommander-xcode--root)))
    (xcommander--compile
     root (xcommander-macos--build-command root clean)
     (lambda () (xcommander--restart-language-servers root)))))

;;;###autoload
(defun xcommander-macos-run ()
  "Build the current Xcode project's macOS app, then open it."
  (interactive)
  (let ((root (xcommander-xcode--root)))
    (xcommander--compile
     root (xcommander-macos--build-command root)
     (lambda ()
       (if-let* ((app (xcommander-macos-built-app root)))
           (progn
             (call-process "open" nil 0 nil app)
             (message "Opened %s" (file-name-nondirectory app)))
         (message "Built, but found no app to open"))))))

(defun xcommander-macos-built-app (root)
  "Return the newest macOS app built for ROOT's project, or nil.
Look in the project's own DerivedData folder when it can be found, or
else in every project's, as XCommander used to."
  (let* ((products (format "Build/Products/%s/*.app" xcommander-configuration))
         (derived-data (xcommander-xcode-derived-data root))
         (pattern (if derived-data
                      (expand-file-name products derived-data)
                    (expand-file-name
                     (concat "*/" products)
                     xcommander-derived-data-directory))))
    (car (sort (file-expand-wildcards pattern t)
               #'file-newer-than-file-p))))

(defun xcommander-app-executable (app)
  "Return the executable inside the APP bundle, or nil."
  (let ((info (expand-file-name "Contents/Info.plist" app)))
    (with-temp-buffer
      (when (zerop (call-process "plutil" nil '(t nil) nil
                                 "-extract" "CFBundleExecutable" "raw"
                                 "-o" "-" info))
        (expand-file-name
         (concat "Contents/MacOS/" (string-trim (buffer-string)))
         app)))))

(provide 'xcommander-xcode)
;;; xcommander-xcode.el ends here
