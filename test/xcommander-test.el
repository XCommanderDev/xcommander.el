;;; xcommander-test.el --- Tests for XCommander  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;;; Commentary:

;; Run with `make test'.  The tests build small project trees in a
;; temporary directory; none of them calls swift or xcodebuild.

;;; Code:

(require 'ert)
(require 'xcommander)

(defmacro xcommander-test-with-tree (files &rest body)
  "Create FILES under a temporary directory, then run BODY.
A name ending in a slash makes a directory, any other an empty file.
BODY sees the directory, with a trailing slash, as `root'."
  (declare (indent 1))
  `(let ((root (file-name-as-directory (make-temp-file "xcommander-" t))))
     (unwind-protect
         (progn
           (dolist (file ,files)
             (let ((path (expand-file-name file root)))
               (if (string-suffix-p "/" file)
                   (make-directory path t)
                 (make-directory (file-name-directory path) t)
                 (write-region "" nil path))))
           ,@body)
       (delete-directory root t))))

;;;; Shell commands

(ert-deftest xcommander-test-shell-command ()
  (should (equal (xcommander--shell-command "swift" nil '("run" ("My App")))
                 "swift run My\\ App")))

(ert-deftest xcommander-test-and-then ()
  (should (equal (xcommander--and-then "a" nil "b") "a && b")))

;;;; Roots

(ert-deftest xcommander-test-spm-root ()
  (xcommander-test-with-tree '("Package.swift" "Sources/Tool/")
    (should (equal (xcommander-spm-root (concat root "Sources/Tool/")) root))
    (should (eq (xcommander-project-type (concat root "Sources/")) 'spm))))

(ert-deftest xcommander-test-xcode-root-from-inside-a-bundle ()
  (xcommander-test-with-tree '("App.xcodeproj/xcshareddata/xcschemes/")
    (should (equal (xcommander-xcode-root
                    (concat root "App.xcodeproj/xcshareddata/xcschemes/"))
                   root))))

(ert-deftest xcommander-test-no-project ()
  (xcommander-test-with-tree '("Notes/")
    (should-not (xcommander-project-type (concat root "Notes/")))))

(ert-deftest xcommander-test-nearest-project-wins ()
  (xcommander-test-with-tree '("App.xcodeproj/"
                               "App/"
                               "Packages/Core/Package.swift"
                               "Packages/Core/Sources/")
    (should (eq (xcommander-project-type (concat root "App/")) 'xcode))
    (should (eq (xcommander-project-type
                 (concat root "Packages/Core/Sources/"))
                'spm))))

(ert-deftest xcommander-test-package-wins-a-tie ()
  (xcommander-test-with-tree '("App.xcodeproj/" "Package.swift")
    (should (eq (xcommander-project-type root) 'spm))))

;;;; Workspaces, projects and schemes

(ert-deftest xcommander-test-workspace-wins ()
  (xcommander-test-with-tree '("App.xcodeproj/" "App.xcworkspace/")
    (should (eq (car (xcommander-xcode-container root)) 'workspace))))

(ert-deftest xcommander-test-scheme-named-after-project ()
  (xcommander-test-with-tree
      '("App.xcodeproj/xcshareddata/xcschemes/Helper.xcscheme"
        "App.xcodeproj/xcuserdata/me.xcuserdatad/xcschemes/app.xcscheme")
    (should (equal (xcommander-xcode-selector-args root)
                   '("-project" "App.xcodeproj" "-scheme" "app")))))

(ert-deftest xcommander-test-first-scheme-otherwise ()
  (xcommander-test-with-tree
      '("App.xcodeproj/xcshareddata/xcschemes/Helper.xcscheme")
    (should (equal (xcommander-xcode-default-scheme
                    (concat root "App.xcodeproj"))
                   "Helper"))))

(ert-deftest xcommander-test-scheme-xcodebuild-makes ()
  ;; No scheme saved, as in a project XcodeGen made.
  (xcommander-test-with-tree '("App.xcworkspace/" "App.xcodeproj/")
    (should (equal (xcommander-xcode-selector-args root)
                   '("-project" "App.xcodeproj" "-scheme" "App")))))

;;;; Build products

(ert-deftest xcommander-test-derived-data-folder ()
  (xcommander-test-with-tree '("Project/My App.xcodeproj/"
                               "DerivedData/My_App-abcdefghijklmnopqrstuvwxyzab/"
                               "DerivedData/My_App_Tests-abcdefghijklmnopqrstuvwxyzab/")
    (let ((xcommander-derived-data-directory (concat root "DerivedData/")))
      (should (equal (xcommander-xcode-derived-data (concat root "Project/"))
                     (concat root "DerivedData/My_App-abcdefghijklmnopqrstuvwxyzab/"))))))

(ert-deftest xcommander-test-derived-data-from-build-server ()
  (xcommander-test-with-tree '("App.xcodeproj/" "Build/")
    (with-temp-file (concat root "buildServer.json")
      (insert (format "{\"build_root\": %S}" (concat root "Build"))))
    (should (equal (xcommander-xcode-derived-data root)
                   (concat root "Build/")))))

;;;; Swift package manifests

(ert-deftest xcommander-test-executable-products ()
  (let ((manifest (json-parse-string
                   "{\"products\": [{\"name\": \"lib\", \"type\": {\"library\": [\"automatic\"]}},
                                    {\"name\": \"tool\", \"type\": {\"executable\": null}}],
                     \"targets\": [{\"name\": \"other\", \"type\": \"executable\"}]}"
                   :object-type 'alist :array-type 'list :null-object nil)))
    (should (equal (xcommander-spm-executables-in-manifest manifest)
                   '("tool")))))

(ert-deftest xcommander-test-executable-targets ()
  (let ((manifest (json-parse-string
                   "{\"products\": [],
                     \"targets\": [{\"name\": \"Core\", \"type\": \"regular\"},
                                   {\"name\": \"tool\", \"type\": \"executable\"}]}"
                   :object-type 'alist :array-type 'list :null-object nil)))
    (should (equal (xcommander-spm-executables-in-manifest manifest)
                   '("tool")))))

;;;; Built apps

(ert-deftest xcommander-test-products-folder ()
  (let ((xcommander-configuration "Debug"))
    (should (equal (xcommander-xcode--products-folder "macosx") "Debug"))
    (should (equal (xcommander-xcode--products-folder "iphonesimulator")
                   "Debug-iphonesimulator"))))

(ert-deftest xcommander-test-app-glob-before-the-first-build ()
  (xcommander-test-with-tree '("Project/My App.xcodeproj/" "DerivedData/")
    (let ((xcommander-derived-data-directory (concat root "DerivedData"))
          (xcommander-configuration "Debug"))
      (should (equal (xcommander-xcode--app-glob (concat root "Project/")
                                                 "iphonesimulator")
                     (concat (shell-quote-argument (concat root "DerivedData/"))
                             "My_App-*/Build/Products/Debug-iphonesimulator/*.app"))))))

(ert-deftest xcommander-test-app-glob-in-known-derived-data ()
  (xcommander-test-with-tree '("App.xcodeproj/" "Build/")
    (with-temp-file (concat root "buildServer.json")
      (insert (format "{\"build_root\": %S}" (concat root "Build"))))
    (let ((xcommander-configuration "Debug"))
      (should (equal (xcommander-xcode--app-glob root "macosx")
                     (concat (shell-quote-argument (concat root "Build"))
                             "/Build/Products/Debug/*.app"))))))

;;;; Simulators

(defconst xcommander-test-simctl-json
  "{\"devices\": {
     \"com.apple.CoreSimulator.SimRuntime.iOS-26-2\": [
       {\"name\": \"iPhone 17\", \"udid\": \"OLD-17\", \"state\": \"Shutdown\"},
       {\"name\": \"My EN (26.2)\", \"udid\": \"MINE\", \"state\": \"Shutdown\"}],
     \"com.apple.CoreSimulator.SimRuntime.watchOS-11-0\": [
       {\"name\": \"Apple Watch\", \"udid\": \"WATCH\", \"state\": \"Shutdown\"}],
     \"com.apple.CoreSimulator.SimRuntime.iOS-27-0\": [
       {\"name\": \"iPhone 17\", \"udid\": \"NEW-17\", \"state\": \"Booted\"}]}}"
  "What `xcrun simctl list devices available -j' prints, shortened.")

(defun xcommander-test-simulators ()
  "Return the simulators of `xcommander-test-simctl-json'."
  (xcommander-simulator--parse
   (json-parse-string xcommander-test-simctl-json
                      :object-type 'alist :array-type 'list)))

(ert-deftest xcommander-test-simulator-parse ()
  (should (equal (xcommander-test-simulators)
                 '((:name "iPhone 17" :udid "NEW-17" :runtime "27.0" :booted t)
                   (:name "iPhone 17" :udid "OLD-17" :runtime "26.2" :booted nil)
                   (:name "My EN (26.2)" :udid "MINE" :runtime "26.2" :booted nil)))))

(ert-deftest xcommander-test-simulator-labels ()
  (let ((simulators (xcommander-test-simulators)))
    (should (equal (mapcar (lambda (simulator)
                             (xcommander-simulator--label simulator simulators))
                           simulators)
                   '("iPhone 17 (iOS 27.0)" "iPhone 17 (iOS 26.2)" "My EN (26.2)")))))

(ert-deftest xcommander-test-simulators-offered ()
  (let ((xcommander-simulators '("My EN (26.2)" "Gone" "iPhone 17")))
    (should (equal (mapcar (lambda (simulator) (plist-get simulator :udid))
                           (xcommander-simulator--offered (xcommander-test-simulators)))
                   '("MINE" "NEW-17")))))

(ert-deftest xcommander-test-simulator-destination ()
  (cl-letf (((symbol-function 'xcommander-simulator-list) #'ignore))
    (let ((xcommander-default-simulator nil))
      (should (equal (xcommander-simulator-destination)
                     "generic/platform=iOS Simulator"))))
  (should (equal (xcommander-simulator-destination '(:udid "MINE"))
                 "platform=iOS Simulator,id=MINE")))

(ert-deftest xcommander-test-simulator-boot-command ()
  (let ((xcommander-simulator-clean-status-bar nil))
    (should (equal (xcommander-simulator--boot-command '(:udid "MINE"))
                   "xcrun simctl bootstatus MINE -b")))
  (let ((xcommander-simulator-clean-status-bar t)
        (xcommander-simulator-status-bar-arguments '("--time" "9:41")))
    (should (equal (xcommander-simulator--boot-command '(:udid "MINE"))
                   (concat "xcrun simctl bootstatus MINE -b && "
                           "{ xcrun simctl status_bar MINE override --time 9\\:41 || true; }")))))

;;;; Running iOS apps

(ert-deftest xcommander-test-ios-install-commands ()
  (should (equal (xcommander-ios--install-commands '(:name "My EN" :udid "MINE"))
                 '("echo Installing\\ on\\ My\\ EN"
                   "{ xcrun simctl terminate MINE \"$BUNDLE_ID\" >/dev/null 2>&1 || true; }"
                   "xcrun simctl install MINE \"$APP\"")))
  (let ((commands (xcommander-ios--install-commands '(:name "My EN" :udid "MINE")
                                                    'fresh 'launch)))
    (should (member "{ xcrun simctl uninstall MINE \"$BUNDLE_ID\" >/dev/null 2>&1 || true; }"
                    commands))
    (should (equal (car (last commands))
                   "xcrun simctl launch --terminate-running-process MINE \"$BUNDLE_ID\""))))

(ert-deftest xcommander-test-ios-run-command-order ()
  (xcommander-test-with-tree '("App.xcodeproj/xcshareddata/xcschemes/App.xcscheme")
    (let* ((xcommander-simulator-clean-status-bar nil)
           (command (xcommander-ios--run-command
                     root '((:name "A" :udid "UA") (:name "B" :udid "UB")))))
      (should (string-prefix-p "{ open -a Simulator 2>/dev/null || true; } && xcrun simctl bootstatus UA -b && xcrun simctl bootstatus UB -b && xcodebuild -resolvePackageDependencies"
                               command))
      ;; Built for the first simulator, installed on both, after the build.
      (should (string-search (concat "-destination "
                                     (shell-quote-argument
                                      "platform=iOS Simulator,id=UA"))
                             command))
      (should (< (string-search " build && APP=" command)
                 (string-search "install UA" command)
                 (string-search "install UB" command))))))

;;;; Logs

(ert-deftest xcommander-test-log-message-types ()
  (should (eq (xcommander-log--message-type
               "2026-12-16 11:29:28.521 E  App[1:2] [com.example:ui] Oops")
              'error))
  (should (eq (xcommander-log--message-type
               "2026-12-16 11:29:28.521 Df App[1:2] [com.example:ui] Hello")
              'default))
  (should (eq (xcommander-log--message-type
               "Timestamp               Ty Process[PID:TID]")
              'header))
  (should-not (xcommander-log--message-type "second line of a message")))

(ert-deftest xcommander-test-log-format-message ()
  (let ((xcommander-log-hide-regexp "noise"))
    (should-not (xcommander-log--format-message "Filtering the log data using \"x\""))
    (should-not (xcommander-log--format-message
                 "2026-12-16 11:29:28.521 Df App[1:2] some noise"))
    (should (eq (get-text-property
                 0 'font-lock-face
                 (xcommander-log--format-message
                  "2026-12-16 11:29:28.521 F  App[1:2] crash"))
                'error))))

(ert-deftest xcommander-test-log-predicate-quotes ()
  (should (string-prefix-p "process == \"My \\\"App\\\"\" AND "
                           (xcommander-log--predicate "My \"App\""))))

(ert-deftest xcommander-test-log-filter-joins-chunks ()
  (with-temp-buffer
    (let* ((buffer (current-buffer))
           (process (make-process :name "xcommander-test" :command '("true")
                                  :noquery t))
           (filter (xcommander-log--filter buffer #'upcase)))
      (funcall filter process "one\r\ntw")
      (should (equal (buffer-string) "ONE\n"))
      (funcall filter process "o\n")
      (should (equal (buffer-string) "ONE\nTWO\n"))
      (delete-process process))))

;;;; New projects

(ert-deftest xcommander-test-new-ios-files ()
  (xcommander-test-with-tree '()
    (xcommander-new--write-files
     root (xcommander-new--ios-files "Demo" "com.example" "17.0"))
    (dolist (file '("Demo/DemoApp.swift" "Demo/ContentView.swift"
                    "Demo/Assets.xcassets/Contents.json" "project.yml" ".gitignore"))
      (should (file-exists-p (expand-file-name file root))))
    (with-temp-buffer
      (insert-file-contents (expand-file-name "project.yml" root))
      (should (search-forward "bundleIdPrefix: com.example" nil t)))))

(provide 'xcommander-test)
;;; xcommander-test.el ends here
