;;; xcommander-project.el --- Find Swift packages and Xcode projects  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Answers "what project am I in?": the root of a Swift package or an
;; Xcode project, the workspace or project xcodebuild should use, its
;; schemes, and where Xcode puts its build products.
;;
;; Most of this reads files directly, which is fast but approximate.
;; The xcmdr helper will answer these questions exactly, with the same
;; model Xcode uses.

;;; Code:

(require 'xcommander-core)
(require 'seq)

(defcustom xcommander-derived-data-directory
  "~/Library/Developer/Xcode/DerivedData/"
  "Where Xcode puts build products, indexes and logs.
Change it if you moved DerivedData in Xcode's Locations settings."
  :type 'directory
  :group 'xcommander)

;;;; Roots

(defun xcommander--start-directory (&optional directory)
  "Return the directory to look for a project from.
DIRECTORY defaults to the current buffer's.  Climb out of .xcodeproj
and .xcworkspace bundles, so that a file inside one (a scheme, for
example) belongs to the project around it."
  (let ((dir (file-name-as-directory
              (expand-file-name
               (or directory
                   (and buffer-file-name
                        (file-name-directory buffer-file-name))
                   default-directory)))))
    (while (string-match-p "\\.\\(?:xcodeproj\\|xcworkspace\\)/" dir)
      (setq dir (file-name-directory (directory-file-name dir))))
    dir))

(defun xcommander--workspace-in (directory)
  "Return the .xcworkspace directly inside DIRECTORY, or nil."
  (car (directory-files directory t "\\.xcworkspace\\'")))

(defun xcommander--project-in (directory)
  "Return the .xcodeproj directly inside DIRECTORY, or nil."
  (car (directory-files directory t "\\.xcodeproj\\'")))

(defun xcommander-spm-root (&optional directory)
  "Return the root of the Swift package around DIRECTORY, or nil.
The root is the nearest directory holding a Package.swift.
DIRECTORY defaults to the current buffer's."
  (when-let* ((root (locate-dominating-file
                    (xcommander--start-directory directory)
                    "Package.swift")))
    (file-name-as-directory (expand-file-name root))))

(defun xcommander-xcode-root (&optional directory)
  "Return the root of the Xcode project around DIRECTORY, or nil.
The root is the nearest directory holding a .xcworkspace or a
.xcodeproj.  DIRECTORY defaults to the current buffer's."
  (when-let* ((root (locate-dominating-file
                    (xcommander--start-directory directory)
                    (lambda (dir)
                      (or (xcommander--workspace-in dir)
                          (xcommander--project-in dir))))))
    (file-name-as-directory (expand-file-name root))))

(defun xcommander-project-type (&optional directory)
  "Return the kind of Swift project around DIRECTORY: `spm', `xcode' or nil.
When a Swift package and an Xcode project are nested, the nearest one
wins, so a local package inside an app's folder counts as a package.
When both sit in the same directory, the Swift package wins."
  (let* ((dir (xcommander--start-directory directory))
         (spm (xcommander-spm-root dir))
         (xcode (xcommander-xcode-root dir)))
    (cond ((and spm xcode)
           ;; Both are parents of DIR, so the longer one is nearer.
           (if (>= (length spm) (length xcode)) 'spm 'xcode))
          (spm 'spm)
          (xcode 'xcode))))

;;;; Workspaces, projects and schemes

(defun xcommander-xcode-container (root)
  "Return the workspace or project xcodebuild should use in ROOT, or nil.
The value is (KIND . FILE), where KIND is `workspace' or `project'.
A workspace wins over a project, as it does in Xcode."
  (if-let* ((workspace (xcommander--workspace-in root)))
      (cons 'workspace workspace)
    (when-let* ((project (xcommander--project-in root)))
      (cons 'project project))))

(defun xcommander-xcode-schemes (container)
  "Return the names of the schemes saved in CONTAINER.
Shared schemes come first, then each user's own.  Schemes that Xcode
generates on the fly live in no file, so they are missing here."
  (let ((shared (expand-file-name "xcshareddata/xcschemes" container))
        (users (expand-file-name "xcuserdata" container)))
    (delete-dups
     (mapcar #'file-name-base
             (append
              (and (file-directory-p shared)
                   (directory-files shared t "\\.xcscheme\\'"))
              (and (file-directory-p users)
                   (directory-files-recursively users "\\.xcscheme\\'")))))))

(defun xcommander-xcode-default-scheme (container)
  "Return the scheme to build CONTAINER with, or nil if it has none.
Prefer the scheme named after CONTAINER: Xcode's templates name the
app's scheme after the project."
  (let ((schemes (xcommander-xcode-schemes container))
        (name (file-name-base container)))
    (or (seq-find (lambda (scheme) (string-equal-ignore-case scheme name))
                  schemes)
        (car schemes))))

(defun xcommander-xcode-selector-args (root)
  "Return the xcodebuild arguments that choose what to build in ROOT.
That's the workspace or project, and a scheme.  File names are
relative to ROOT.

When no scheme is saved, as in projects XcodeGen makes, use the
project and the scheme xcodebuild makes on the fly for the target
named after it.  Building the target itself would put the app in the
project's build folder instead of DerivedData, where SourceKit-LSP and
XCommander look for it."
  (pcase-let ((`(,kind . ,container)
               (or (xcommander-xcode-container root)
                   (user-error "No .xcworkspace or .xcodeproj in %s" root))))
    (if-let* ((scheme (xcommander-xcode-default-scheme container)))
        (list (format "-%s" kind) (file-name-nondirectory container)
              "-scheme" scheme)
      (if-let* ((project (xcommander--project-in root)))
          (list "-project" (file-name-nondirectory project)
                "-scheme" (file-name-base project))
        (user-error "No scheme in %s, and no project to fall back on"
                    (file-name-nondirectory container))))))

;;;; Build products

(defun xcommander--read-json-file (file)
  "Parse the JSON in FILE into alists and lists, or return nil."
  (ignore-errors
    (with-temp-buffer
      (insert-file-contents file)
      (json-parse-buffer :object-type 'alist :array-type 'list
                         :null-object nil))))

(defun xcommander-xcode--derived-data-name (root)
  "Return how the DerivedData folder of ROOT's project starts, or nil.
Xcode names it after the workspace or project, with spaces turned
into underscores, then adds a dash and a hash."
  (when-let* ((container (cdr (xcommander-xcode-container root))))
    (string-replace " " "_" (file-name-base container))))

(defun xcommander-xcode-derived-data (root)
  "Return the DerivedData folder of ROOT's project, or nil.
Read it from the buildServer.json that xcode-build-server writes.
Without one, look for the NAME-HASH folder Xcode makes for the
workspace or project, and take the newest if there are several."
  (or (when-let* ((json (xcommander--read-json-file
                         (expand-file-name "buildServer.json" root)))
                  (build-root (alist-get 'build_root json)))
        (and (stringp build-root)
             (file-directory-p build-root)
             (file-name-as-directory build-root)))
      (when-let* ((name (xcommander-xcode--derived-data-name root))
                  (base (expand-file-name xcommander-derived-data-directory))
                  ((file-directory-p base))
                  ;; The hash is 28 lowercase letters.
                  (folders (directory-files
                            base t
                            (format "\\`%s-[a-z]\\{28\\}\\'"
                                    (regexp-quote name)))))
        (file-name-as-directory
         (car (sort folders #'file-newer-than-file-p))))))

(provide 'xcommander-project)
;;; xcommander-project.el ends here
