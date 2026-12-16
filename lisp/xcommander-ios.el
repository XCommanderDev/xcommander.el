;;; xcommander-ios.el --- Build and run iOS apps in simulators  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Commands for the iOS apps of Xcode projects, in simulators.
;;
;; Running is one shell command in a compilation buffer: boot the
;; simulators, build, then install the app on each one.  Once it
;; succeeds, Emacs launches the app and shows its logs.

;;; Code:

(require 'xcommander-core)
(require 'xcommander-project)
(require 'xcommander-xcode)
(require 'xcommander-simulator)
(require 'xcommander-log)

(defconst xcommander-ios--sdk "iphonesimulator"
  "The SDK iOS apps are built with to run in a simulator.")

;;;; Building

;;;###autoload
(defun xcommander-ios-build (&optional clean)
  "Build the current Xcode project's iOS app for the simulator.
Build for the booted simulator; see `xcommander-simulator-destination'.
With a prefix argument CLEAN, clean first."
  (interactive "P")
  (let ((root (xcommander-xcode--root)))
    (xcommander--compile
     root (xcommander-xcode--build-command
           root xcommander-ios--sdk (xcommander-simulator-destination) clean)
     (lambda () (xcommander--restart-language-servers root)))))

;;;###autoload
(defun xcommander-ios-clean ()
  "Clean the current Xcode project's iOS app, and delete its index.
SourceKit-LSP rebuilds the index at the next build.  Deleting it helps
when it holds on to symbols that no longer exist."
  (interactive)
  (let* ((root (xcommander-xcode--root))
         (index (when-let* ((derived-data (xcommander-xcode-derived-data root)))
                  (expand-file-name "Index.noindex" derived-data))))
    (xcommander--compile
     root (xcommander--and-then
           (xcommander-xcode--xcodebuild
            root xcommander-ios--sdk (xcommander-simulator-destination) "clean")
           (and index (file-directory-p index)
                (xcommander--shell-command "rm" "-rf" index))))))

;;;; Running

(defun xcommander-ios--find-app-commands (root)
  "Return the shell commands that set APP and BUNDLE_ID after a build.
APP is the newest app built for the simulator by ROOT's project, and
BUNDLE_ID its bundle identifier.  Stop when there is no app."
  (list
   (format "APP=$(ls -dt %s 2>/dev/null | head -n 1)"
           (xcommander-xcode--app-glob root xcommander-ios--sdk))
   "{ [ -n \"$APP\" ] || { echo 'Built, but found no app in DerivedData' >&2; exit 1; }; }"
   "BUNDLE_ID=$(plutil -extract CFBundleIdentifier raw \"$APP/Info.plist\")"))

(defun xcommander-ios--install-commands (simulator &optional fresh launch)
  "Return the shell commands that install APP on SIMULATOR.
APP and BUNDLE_ID are set by `xcommander-ios--find-app-commands'.
Quit the app first.  When FRESH is non-nil, uninstall it too, which
deletes its data.  When LAUNCH is non-nil, launch it afterwards."
  (let ((udid (plist-get simulator :udid)))
    (delq nil
          (list
           (xcommander--shell-command
            "echo" (format "Installing on %s" (plist-get simulator :name)))
           (format "{ %s \"$BUNDLE_ID\" >/dev/null 2>&1 || true; }"
                   (xcommander--shell-command "xcrun" "simctl" "terminate" udid))
           (and fresh
                (format "{ %s \"$BUNDLE_ID\" >/dev/null 2>&1 || true; }"
                        (xcommander--shell-command "xcrun" "simctl" "uninstall" udid)))
           (format "%s \"$APP\""
                   (xcommander--shell-command "xcrun" "simctl" "install" udid))
           (and launch
                (format "%s \"$BUNDLE_ID\""
                        (xcommander--shell-command
                         "xcrun" "simctl" "launch" "--terminate-running-process"
                         udid)))))))

(defun xcommander-ios--run-command (root simulators &optional fresh watching)
  "Return the shell command that builds ROOT's app and installs it on SIMULATORS.
It boots the simulators first, and builds for the first one.  FRESH
is as in `xcommander-ios--install-commands'.  When WATCHING is
non-nil, the command runs again at each change: it launches the app
itself, and leaves the focus where it is."
  (apply #'xcommander--and-then
         ;; Some Xcodes have no Simulator app: carry on without it.
         (format "{ open %s-a Simulator 2>/dev/null || true; }"
                 (if watching "-g " ""))
         (append
          (mapcar #'xcommander-simulator--boot-command simulators)
          (list (xcommander-xcode--build-command
                 root xcommander-ios--sdk
                 (xcommander-simulator-destination (car simulators))))
          (xcommander-ios--find-app-commands root)
          (mapcan (lambda (simulator)
                    (xcommander-ios--install-commands simulator fresh watching))
                  simulators))))

(defun xcommander-ios--read-simulators ()
  "Check that we're in an Xcode project, then ask for simulators."
  (xcommander-xcode--root)
  (xcommander-simulator-read-multiple "Run on simulators"))

;;;###autoload
(defun xcommander-ios-run (simulators &optional fresh)
  "Build the current project's iOS app and run it on SIMULATORS.
Boot them, build, install the app on each one, then launch it and
show its logs.  Interactively, ask for the simulators.  With a prefix
argument FRESH, uninstall the app first, which deletes its data."
  (interactive (list (xcommander-ios--read-simulators) current-prefix-arg))
  (let ((root (xcommander-xcode--root)))
    (xcommander--compile
     root (xcommander-ios--run-command root simulators fresh)
     (lambda ()
       (xcommander-log-stop)
       (xcommander-log-show root simulators 'launch)))))

;;;###autoload
(defun xcommander-ios-run-fresh (simulators)
  "Like `xcommander-ios-run' on SIMULATORS, but uninstall the app first.
That deletes the app's data, so it starts as if newly installed."
  (interactive (list (xcommander-ios--read-simulators)))
  (xcommander-ios-run simulators 'fresh))

;;;; Watching

(defconst xcommander-ios--watch-buffer "*xcommander watch*"
  "The buffer showing the builds that `xcommander-ios-watch' starts.")

;;;###autoload
(defun xcommander-ios-watch (simulators)
  "Run the app on SIMULATORS again whenever a Swift file changes.
Changes made outside Emacs count too.  It needs fd and entr.

What the app prints doesn't show while watching, because each run
replaces the app.  Its log messages show, once it has been built."
  (interactive (list (xcommander-ios--read-simulators)))
  (dolist (program '("fd" "entr"))
    (unless (executable-find program)
      (user-error "Can't find %s; install it with `brew install %s'" program program)))
  (xcommander-ios-watch-stop)
  (let* ((root (xcommander-xcode--root))
         (default-directory root))
    (compilation-start
     (format "%s | entr -n -r sh -c %s"
             (xcommander--shell-command "fd" "--type" "file" "--extension" "swift")
             (shell-quote-argument
              (xcommander-ios--run-command root simulators nil 'watching)))
     nil (lambda (_mode) xcommander-ios--watch-buffer))
    (when (xcommander-xcode-built-app root xcommander-ios--sdk)
      (xcommander-log-show root simulators))))

;;;###autoload
(defun xcommander-ios-watch-stop ()
  "Stop `xcommander-ios-watch' and the logs it shows."
  (interactive)
  (when-let* ((buffer (get-buffer xcommander-ios--watch-buffer))
              (process (get-buffer-process buffer)))
    (delete-process process)
    (xcommander-log-stop)
    (message "Stopped watching")))

(provide 'xcommander-ios)
;;; xcommander-ios.el ends here
