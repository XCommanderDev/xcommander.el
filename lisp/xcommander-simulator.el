;;; xcommander-simulator.el --- Find, choose and boot iOS simulators  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; The iOS simulators, as `xcrun simctl' sees them.  A simulator is a
;; plist (:name NAME :udid UDID :runtime VERSION :booted BOOLEAN).
;;
;; Booting can take a while, so XCommander doesn't boot from Emacs
;; Lisp: it puts the boot commands at the start of the shell command
;; that builds and installs the app.  They show in the compilation
;; buffer, and Emacs stays responsive.

;;; Code:

(require 'xcommander-core)
(require 'seq)

(defcustom xcommander-simulators nil
  "Names of the simulators to offer when XCommander asks for some.
When nil, offer every available iOS simulator."
  :type '(repeat string)
  :group 'xcommander)

(defcustom xcommander-default-simulator nil
  "Name of the simulator to build for when none is booted.
When nil, build for any iOS simulator."
  :type '(choice (const :tag "Any" nil) string)
  :group 'xcommander)

(defcustom xcommander-simulator-clean-status-bar t
  "When non-nil, give the simulators XCommander boots a clean status bar.
That's the status bar of Apple's screenshots, set by
`xcommander-simulator-status-bar-arguments', so any screenshot is ready
for the App Store.  It lasts until the simulator shuts down; use
`xcommander-simulator-restore-status-bar' to undo it sooner."
  :type 'boolean
  :group 'xcommander)

(defcustom xcommander-simulator-status-bar-arguments
  '("--time" "9:41"
    "--dataNetwork" "wifi" "--wifiMode" "active" "--wifiBars" "3"
    "--cellularMode" "active" "--cellularBars" "4" "--operatorName" ""
    "--batteryState" "charged" "--batteryLevel" "100")
  "Arguments for `xcrun simctl status_bar DEVICE override'.
The default is Apple's: 9:41, full Wi-Fi and cellular bars, a full
battery and no carrier name.  Run `xcrun simctl help status_bar' for
the other options."
  :type '(repeat string)
  :group 'xcommander)

;;;; Listing

(defun xcommander-simulator--parse (json)
  "Return the iOS simulators in JSON, newest iOS first.
JSON is the parsed output of `xcrun simctl list devices -j'."
  (let (simulators)
    (pcase-dolist (`(,runtime . ,devices) (alist-get 'devices json))
      (when (string-match "SimRuntime\\.iOS-\\([0-9-]+\\)\\'"
                          (symbol-name runtime))
        (let ((version (string-replace "-" "." (match-string 1 (symbol-name runtime)))))
          (dolist (device devices)
            (push (list :name (alist-get 'name device)
                        :udid (alist-get 'udid device)
                        :runtime version
                        :booted (equal (alist-get 'state device) "Booted"))
                  simulators)))))
    ;; `sort' is stable, so each runtime's simulators keep their order.
    (sort (nreverse simulators)
          (lambda (a b)
            (version< (plist-get b :runtime) (plist-get a :runtime))))))

(defun xcommander-simulator-list ()
  "Return the available iOS simulators, newest iOS first."
  (xcommander-simulator--parse
   (xcommander--process-json "xcrun" "simctl" "list" "devices" "available" "-j")))

(defun xcommander-simulator--named (name simulators)
  "Return the first of SIMULATORS called NAME, or nil.
SIMULATORS come newest iOS first, so that's the one with the newest
iOS when several have that name."
  (and name
       (seq-find (lambda (simulator) (equal (plist-get simulator :name) name))
                 simulators)))

(defun xcommander-simulator--offered (simulators)
  "Return the SIMULATORS to offer, following `xcommander-simulators'."
  (if xcommander-simulators
      (delq nil (mapcar (lambda (name) (xcommander-simulator--named name simulators))
                        xcommander-simulators))
    simulators))

(defun xcommander-simulator--label (simulator simulators)
  "Return how to show SIMULATOR when asking for one of SIMULATORS.
That's its name, followed by its iOS version when another simulator
has the same name."
  (let ((name (plist-get simulator :name)))
    (if (cdr (seq-filter (lambda (other) (equal (plist-get other :name) name))
                         simulators))
        (format "%s (iOS %s)" name (plist-get simulator :runtime))
      name)))

(defun xcommander-simulator-booted (&optional simulators)
  "Return the booted simulators among SIMULATORS, or among all of them."
  (seq-filter (lambda (simulator) (plist-get simulator :booted))
              (or simulators (xcommander-simulator-list))))

(defun xcommander-simulator-read-multiple (&optional prompt)
  "Ask for one or more simulators, with PROMPT, and return them.
The booted ones are the default."
  (let* ((simulators (xcommander-simulator--offered (xcommander-simulator-list)))
         (table (mapcar (lambda (simulator)
                          (cons (xcommander-simulator--label simulator simulators)
                                simulator))
                        simulators))
         (default (mapconcat #'car
                             (seq-filter (lambda (entry) (plist-get (cdr entry) :booted))
                                         table)
                             ","))
         (chosen (completing-read-multiple
                  (format-prompt (or prompt "Simulators")
                                 (and (not (string-empty-p default)) default))
                  table nil t nil nil default)))
    (or (mapcar (lambda (label) (cdr (assoc label table))) chosen)
        (user-error "No simulator chosen"))))

;;;; Building and booting

(defun xcommander-simulator-destination (&optional simulator)
  "Return the xcodebuild destination for SIMULATOR.
Without SIMULATOR, use the first booted one, then the one named by
`xcommander-default-simulator', and finally any iOS simulator."
  (let* ((simulators (and (not simulator) (xcommander-simulator-list)))
         (simulator (or simulator
                        (car (xcommander-simulator-booted simulators))
                        (xcommander-simulator--named
                         xcommander-default-simulator simulators))))
    (if simulator
        (format "platform=iOS Simulator,id=%s" (plist-get simulator :udid))
      "generic/platform=iOS Simulator")))

(defun xcommander-simulator--boot-command (simulator)
  "Return the shell command that boots SIMULATOR and waits for it.
It does nothing to a simulator that is already booted.  It also sets
the clean status bar when `xcommander-simulator-clean-status-bar' is
non-nil, but carries on if that fails."
  (let ((udid (plist-get simulator :udid)))
    (xcommander--and-then
     (xcommander--shell-command "xcrun" "simctl" "bootstatus" udid "-b")
     (and xcommander-simulator-clean-status-bar
          (format "{ %s || true; }"
                  (xcommander--shell-command
                   "xcrun" "simctl" "status_bar" udid "override"
                   xcommander-simulator-status-bar-arguments))))))

;;;###autoload
(defun xcommander-simulator-restore-status-bar ()
  "Give the booted simulators their live status bar back."
  (interactive)
  (let ((booted (xcommander-simulator-booted)))
    (dolist (simulator booted)
      (call-process "xcrun" nil nil nil
                    "simctl" "status_bar" (plist-get simulator :udid) "clear"))
    (message "Restored the status bar of %d simulator%s"
             (length booted) (if (= (length booted) 1) "" "s"))))

(provide 'xcommander-simulator)
;;; xcommander-simulator.el ends here
