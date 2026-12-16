;;; xcommander-new.el --- Start new iOS projects  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Start a SwiftUI app without Xcode.  XCommander writes the sources
;; and a project.yml, and XcodeGen (brew install xcodegen) turns that
;; into an Xcode project.  Keep project.yml: run `xcodegen generate'
;; again whenever you add files, instead of adding them in Xcode.

;;; Code:

(require 'xcommander-core)
(require 'xcommander-lsp)

(defcustom xcommander-bundle-id-prefix nil
  "How the bundle identifiers of new apps start, such as \"com.example\".
When nil, ask each time."
  :type '(choice (const :tag "Ask" nil) string)
  :group 'xcommander)

(defcustom xcommander-ios-deployment-target "17.0"
  "The oldest iOS that new apps run on."
  :type 'string
  :group 'xcommander)

(defun xcommander-new--ios-files (name bundle-id-prefix deployment-target)
  "Return the files of a new iOS app called NAME.
BUNDLE-ID-PREFIX and DEPLOYMENT-TARGET go in its project.yml.  The
value is a list of (FILE . CONTENTS), with FILE relative to the
project's root."
  `((,(format "%s/%sApp.swift" name name)
     . ,(format "import SwiftUI

@main
struct %sApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
" name))
    (,(format "%s/ContentView.swift" name)
     . "import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack {
            Image(systemName: \"globe\")
                .imageScale(.large)
                .foregroundStyle(.tint)
            Text(\"Hello, world!\")
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
")
    (,(format "%s/Assets.xcassets/Contents.json" name)
     . "{
  \"info\" : {
    \"author\" : \"xcode\",
    \"version\" : 1
  }
}
")
    ;; The build fails without an app icon set, even an empty one.
    (,(format "%s/Assets.xcassets/AppIcon.appiconset/Contents.json" name)
     . "{
  \"images\" : [
    {
      \"idiom\" : \"universal\",
      \"platform\" : \"ios\",
      \"size\" : \"1024x1024\"
    }
  ],
  \"info\" : {
    \"author\" : \"xcode\",
    \"version\" : 1
  }
}
")
    (,(format "%s/Assets.xcassets/AccentColor.colorset/Contents.json" name)
     . "{
  \"colors\" : [
    {
      \"idiom\" : \"universal\"
    }
  ],
  \"info\" : {
    \"author\" : \"xcode\",
    \"version\" : 1
  }
}
")
    ("project.yml"
     . ,(format "name: %s
options:
  bundleIdPrefix: %s
  deploymentTarget:
    iOS: \"%s\"
targets:
  %s:
    type: application
    platform: iOS
    sources:
      - %s
    settings:
      GENERATE_INFOPLIST_FILE: YES
      INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES
      INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents: YES
      INFOPLIST_KEY_UILaunchScreen_Generation: YES
      INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad: \"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight\"
      INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone: \"UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight\"
      SWIFT_EMIT_LOC_STRINGS: YES
" name bundle-id-prefix deployment-target name name))
    (".gitignore"
     . "# Xcode
xcuserdata/
DerivedData/
build/
*.ipa
*.dSYM
*.dSYM.zip

# Swift Package Manager
.build/

# xcode-build-server writes absolute paths, so it's per machine.
buildServer.json

.DS_Store
")))

(defun xcommander-new--write-files (root files)
  "Write FILES, from `xcommander-new--ios-files', under ROOT."
  (pcase-dolist (`(,file . ,contents) files)
    (let ((path (expand-file-name file root)))
      (make-directory (file-name-directory path) t)
      (write-region contents nil path nil 'silent))))

;;;###autoload
(defun xcommander-ios-new-project (name bundle-id-prefix directory)
  "Start a SwiftUI iOS app called NAME, in a new folder inside DIRECTORY.
Its bundle identifier is BUNDLE-ID-PREFIX, a dot and NAME.  Generate
its Xcode project with XcodeGen, write its buildServer.json when
xcode-build-server is installed, and open its ContentView.swift."
  (interactive
   (progn
     (unless (executable-find "xcodegen")
       (user-error "Can't find xcodegen; install it with `brew install xcodegen'"))
     (list (read-string "App name: ")
           (or xcommander-bundle-id-prefix
               (read-string "Bundle identifier prefix (e.g. com.example): "))
           (read-directory-name "Create it in: " nil nil t))))
  (unless (string-match-p "\\`[A-Za-z_][A-Za-z0-9_]*\\'" name)
    (user-error "Use letters, digits and underscores for the name, as in Swift"))
  (when (string-empty-p bundle-id-prefix)
    (user-error "The bundle identifier prefix can't be empty"))
  (let ((root (file-name-as-directory (expand-file-name name directory))))
    (when (file-exists-p root)
      (user-error "%s exists already" root))
    (xcommander-new--write-files
     root (xcommander-new--ios-files name bundle-id-prefix
                                     xcommander-ios-deployment-target))
    (let ((default-directory root))
      (with-temp-buffer
        (unless (eq 0 (call-process "xcodegen" nil t nil "generate"))
          (user-error "XcodeGen failed: %s" (string-trim (buffer-string))))))
    (when (executable-find xcommander-build-server-program)
      (xcommander-build-server-write root))
    (find-file (expand-file-name (format "%s/ContentView.swift" name) root))
    (message "Created %s" root)))

(provide 'xcommander-new)
;;; xcommander-new.el ends here
