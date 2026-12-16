;;; xcommander.el --- Make Emacs a home for Swift development  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans

;; Author: wassimans
;; URL: https://github.com/XCommanderDev/xcommander.el
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: languages, tools, processes

;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; XCommander makes Emacs a complete environment for Swift: Swift
;; packages and Xcode projects, built, run, tested and debugged without
;; leaving the editor.  Xcode stays around for what only it does well.
;;
;; Loading XCommander changes nothing by itself: it only defines
;; commands.  Bind them to keys, or call them with M-x:
;;
;;   Swift packages   `xcommander-spm-build', `xcommander-spm-test',
;;                    `xcommander-spm-run', `xcommander-spm-clean'
;;   macOS apps       `xcommander-macos-build', `xcommander-macos-run'
;;   iOS apps         `xcommander-ios-build', `xcommander-ios-run',
;;                    `xcommander-ios-run-fresh', `xcommander-ios-clean',
;;                    `xcommander-ios-watch', `xcommander-ios-watch-stop',
;;                    `xcommander-ios-new-project'
;;   Logs             `xcommander-log-start', `xcommander-log-stop',
;;                    `xcommander-log-clear'
;;   Simulators       `xcommander-simulator-restore-status-bar'
;;   SourceKit-LSP    `xcommander-lsp-mode-setup', `xcommander-eglot-setup',
;;                    `xcommander-build-server-ensure',
;;                    `xcommander-build-server-regenerate'
;;   Debugging        `xcommander-dap-mode-setup'

;;; Code:

(require 'xcommander-core)
(require 'xcommander-project)
(require 'xcommander-spm)
(require 'xcommander-xcode)
(require 'xcommander-simulator)
(require 'xcommander-log)
(require 'xcommander-ios)
(require 'xcommander-lsp)
(require 'xcommander-new)
(require 'xcommander-debug)

(provide 'xcommander)
;;; xcommander.el ends here
