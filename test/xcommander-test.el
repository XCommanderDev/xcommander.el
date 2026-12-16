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

(ert-deftest xcommander-test-target-without-scheme ()
  (xcommander-test-with-tree '("App.xcodeproj/")
    (let ((selector (xcommander-xcode-selector-args root)))
      (should (equal selector '("-project" "App.xcodeproj" "-target" "App")))
      (should (equal (xcommander-xcode--resolve-args selector)
                     '("-project" "App.xcodeproj"))))))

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

(provide 'xcommander-test)
;;; xcommander-test.el ends here
