;;; xcommander-xcode.el --- Build and run Xcode projects  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; What every Xcode project needs, whatever it runs on: the xcodebuild
;; command line, and finding the app a build made.  Also the commands
;; for macOS apps.  iOS apps have theirs in xcommander-ios.el.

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

;;;; xcodebuild

(defun xcommander-xcode--xcodebuild (root sdk destination &rest actions)
  "Return the xcodebuild command that runs ACTIONS on ROOT's project.
SDK is an SDK name, such as \"macosx\" or \"iphonesimulator\".
DESTINATION is an xcodebuild destination, or nil to let xcodebuild
choose.  ACTIONS are xcodebuild actions, such as \"clean\" and \"build\"."
  (xcommander--shell-command
   "xcodebuild" (xcommander-xcode-selector-args root)
   "-configuration" xcommander-configuration "-sdk" sdk
   (and destination (list "-destination" destination))
   ;; Write the index SourceKit-LSP reads.
   "COMPILER_INDEX_STORE_ENABLE=YES"
   actions))

(defun xcommander-xcode--build-command (root sdk &optional destination clean)
  "Return the shell command that builds ROOT's project for SDK.
It resolves Swift package dependencies first.  DESTINATION is as in
`xcommander-xcode--xcodebuild'.  When CLEAN is non-nil, clean before
building."
  (xcommander--and-then
   (xcommander--shell-command
    "xcodebuild" "-resolvePackageDependencies"
    (xcommander-xcode-selector-args root))
   (apply #'xcommander-xcode--xcodebuild root sdk destination
          (append (and clean '("clean")) '("build")))))

;;;; Built apps

(defun xcommander-xcode--products-folder (sdk)
  "Return the name of the folder where Xcode puts what it builds for SDK.
It's the configuration alone for macOS, and the configuration followed
by the SDK for the other platforms, as in Debug-iphonesimulator."
  (if (equal sdk "macosx")
      xcommander-configuration
    (format "%s-%s" xcommander-configuration sdk)))

(defun xcommander-xcode-built-app (root sdk)
  "Return the newest app built for SDK by ROOT's project, or nil.
Look in the project's own DerivedData folder when it can be found, or
else in every project's, as XCommander used to."
  (let* ((products (format "Build/Products/%s/*.app"
                           (xcommander-xcode--products-folder sdk)))
         (derived-data (xcommander-xcode-derived-data root))
         (pattern (if derived-data
                      (expand-file-name products derived-data)
                    (expand-file-name
                     (concat "*/" products)
                     xcommander-derived-data-directory))))
    (car (sort (file-expand-wildcards pattern t)
               #'file-newer-than-file-p))))

(defun xcommander-xcode--app-glob (root sdk)
  "Return a shell pattern matching the apps built for SDK by ROOT's project.
A command that builds, then installs, must find the app after the
build, perhaps the first one, when the DerivedData folder doesn't
exist yet.  So leave it to the shell: everything is quoted except
the wildcards."
  (let ((products (concat "/Build/Products/"
                          (shell-quote-argument
                           (xcommander-xcode--products-folder sdk))
                          "/*.app")))
    (if-let* ((derived-data (xcommander-xcode-derived-data root)))
        (concat (shell-quote-argument (directory-file-name derived-data))
                products)
      (concat (shell-quote-argument
               (file-name-as-directory
                (expand-file-name xcommander-derived-data-directory)))
              (shell-quote-argument
               (or (xcommander-xcode--derived-data-name root) ""))
              "-*" products))))

(defun xcommander-app-info (app key)
  "Return the value of KEY in the Info.plist of the APP bundle, or nil.
A macOS app keeps its Info.plist in Contents/, an iOS app at the top."
  (when-let* ((plist (seq-find #'file-exists-p
                               (list (expand-file-name "Contents/Info.plist" app)
                                     (expand-file-name "Info.plist" app)))))
    (xcommander--process-output "plutil" "-extract" key "raw" "-o" "-" plist)))

(defun xcommander-app-executable (app)
  "Return the executable inside the APP bundle, or nil."
  (when-let* ((name (xcommander-app-info app "CFBundleExecutable")))
    (let ((macos (expand-file-name "Contents/MacOS" app)))
      (expand-file-name name (if (file-directory-p macos) macos app)))))

;;;; macOS apps

;;;###autoload
(defun xcommander-macos-build (&optional clean)
  "Build the current Xcode project's macOS app.
With a prefix argument CLEAN, clean first."
  (interactive "P")
  (let ((root (xcommander-xcode--root)))
    (xcommander--compile
     root (xcommander-xcode--build-command root "macosx" nil clean)
     (lambda () (xcommander--restart-language-servers root)))))

;;;###autoload
(defun xcommander-macos-run ()
  "Build the current Xcode project's macOS app, then open it."
  (interactive)
  (let ((root (xcommander-xcode--root)))
    (xcommander--compile
     root (xcommander-xcode--build-command root "macosx")
     (lambda ()
       (if-let* ((app (xcommander-xcode-built-app root "macosx")))
           (progn
             (call-process "open" nil 0 nil app)
             (message "Opened %s" (file-name-nondirectory app)))
         (message "Built, but found no app to open"))))))

(provide 'xcommander-xcode)
;;; xcommander-xcode.el ends here
