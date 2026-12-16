;;; xcommander-log.el --- Show what an app in a simulator logs  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  wassimans
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Each simulator gets a log buffer, fed by two processes:
;;
;; - the app itself, launched by `simctl launch --console-pty', which
;;   passes on what the app prints, with print() for example;
;; - `log stream' inside the simulator, which passes on the app's
;;   unified logging messages, from Logger or os_log.
;;
;; The log stream only lets through the messages the app's own code
;; sends, plus errors and faults from anywhere in the app's process.
;; The system frameworks send hundreds of messages a second; filtering
;; them in the simulator means Emacs never sees them.

;;; Code:

(require 'xcommander-core)
(require 'xcommander-xcode)
(require 'xcommander-simulator)
(require 'seq)

(defcustom xcommander-log-level "debug"
  "The lowest level of the app's own messages to show.
Errors and faults show at any level."
  :type '(choice (const "default") (const "info") (const "debug"))
  :group 'xcommander)

(defcustom xcommander-log-hide-regexp nil
  "When non-nil, hide the log messages that match this regexp.
It applies to unified logging messages, not to what the app prints."
  :type '(choice (const :tag "Show everything" nil) regexp)
  :group 'xcommander)

(defvar-local xcommander-log--processes nil
  "The processes that write into this log buffer.")

(define-derived-mode xcommander-log-mode special-mode "XCommander Log"
  "Major mode for the logs of an app running in a simulator."
  (setq-local truncate-lines t)
  (add-hook 'kill-buffer-hook #'xcommander-log--delete-processes nil t))

(defun xcommander-log--delete-processes ()
  "Stop the processes that write into the current buffer.
Return how many were still running."
  (prog1 (seq-count #'process-live-p xcommander-log--processes)
    (mapc #'delete-process xcommander-log--processes)
    (setq xcommander-log--processes nil)))

;;;; Reading log lines

(defun xcommander-log--predicate (executable)
  "Return the `log stream' predicate for the app whose executable is EXECUTABLE.
It keeps the messages sent from code inside the app bundle, and the
errors and faults of the whole process.  Debug builds link Apple code
into the app too, for SwiftUI previews; its subsystems start with
com.apple., so they don't count as the app's."
  (format "process == \"%s\" AND ((senderImagePath CONTAINS \".app/\" AND NOT subsystem BEGINSWITH \"com.apple.\") OR messageType == error OR messageType == fault)"
          (replace-regexp-in-string "[\"\\]" "\\\\\\&" executable)))

(defun xcommander-log--message-type (line)
  "Return the type of LINE, a message from `log stream --style compact'.
That's `error', `fault', `info', `debug' or `default'.  Return
`header' for the lines `log stream' prints before any message, and nil
for the other lines, like the rest of a message that spans lines."
  (cond ((string-match "\\`[0-9-]+ [0-9:.]+ \\([A-Za-z]+\\) " line)
         (pcase (match-string 1 line)
           ("E" 'error) ("F" 'fault) ("I" 'info) ("Db" 'debug) (_ 'default)))
        ((string-match-p "\\`\\(?:Filtering the log data\\|Timestamp  \\|getpwuid_r\\)"
                         line)
         'header)))

(defun xcommander-log--format-message (line)
  "Return LINE from `log stream' as it should show, or nil to hide it."
  (let ((type (xcommander-log--message-type line)))
    (unless (or (eq type 'header)
                (and xcommander-log-hide-regexp
                     (string-match-p xcommander-log-hide-regexp line)))
      (propertize line 'font-lock-face
                  (pcase type
                    ((or 'error 'fault) 'error)
                    ((or 'info 'debug) 'shadow))))))

(defun xcommander-log--insert (buffer text)
  "Append TEXT to BUFFER.
Windows showing the end of BUFFER keep showing it, like `tail -f'."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (let ((inhibit-read-only t)
            (followers (seq-filter (lambda (window)
                                     (= (window-point window) (point-max)))
                                   (get-buffer-window-list buffer nil t)))
            (at-end (= (point) (point-max))))
        (save-excursion
          (goto-char (point-max))
          (insert text))
        (when at-end (goto-char (point-max)))
        (dolist (window followers)
          (set-window-point window (point-max)))))))

(defun xcommander-log--filter (buffer format-line)
  "Return a process filter that writes lines into BUFFER.
FORMAT-LINE takes each complete line and returns the text to show, or
nil to drop it.  An unfinished line waits for the rest."
  (lambda (process output)
    (let* ((text (concat (process-get process 'xcommander-partial)
                         (string-replace "\r" "" output)))
           (lines (split-string text "\n")))
      (process-put process 'xcommander-partial (car (last lines)))
      (when-let* ((shown (delq nil (mapcar format-line (butlast lines)))))
        (xcommander-log--insert buffer (concat (string-join shown "\n") "\n"))))))

;;;; Starting and stopping

(defun xcommander-log--start-process (buffer name command format-line)
  "Start process NAME running COMMAND, and write its lines into BUFFER.
FORMAT-LINE is as in `xcommander-log--filter'."
  (let ((process (make-process :name name
                               :command command
                               :connection-type 'pipe
                               :noquery t
                               :filter (xcommander-log--filter buffer format-line)
                               :sentinel #'ignore)))
    (with-current-buffer buffer
      (push process xcommander-log--processes))
    process))

(defun xcommander-log--start-simulator (simulator bundle-id executable launch)
  "Show the logs of app BUNDLE-ID, whose executable is EXECUTABLE, on SIMULATOR.
When LAUNCH is non-nil, also launch the app, again if it is running,
to show what it prints.  Return the log buffer."
  (let* ((name (plist-get simulator :name))
         (udid (plist-get simulator :udid))
         (buffer (get-buffer-create (format "*xcommander log: %s*" name))))
    (with-current-buffer buffer
      (xcommander-log--delete-processes)
      (xcommander-log-mode)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize (format "%s on %s\n" executable name)
                            'font-lock-face 'font-lock-comment-face))))
    ;; Stream first, so the stream catches what the app logs as it starts.
    (xcommander-log--start-process
     buffer (format "xcommander-log-stream<%s>" name)
     (list "xcrun" "simctl" "spawn" udid "log" "stream"
           "--style" "compact" "--type" "log" "--level" xcommander-log-level
           "--predicate" (xcommander-log--predicate executable))
     #'xcommander-log--format-message)
    (when launch
      (xcommander-log--start-process
       buffer (format "xcommander-app<%s>" name)
       (list "xcrun" "simctl" "launch" "--console-pty"
             "--terminate-running-process" udid bundle-id)
       #'identity))
    buffer))

(defun xcommander-log-show (root simulators &optional launch)
  "Show the logs of ROOT's iOS app on each of SIMULATORS.
When LAUNCH is non-nil, launch the app too; see
`xcommander-log--start-simulator'."
  (let* ((app (or (xcommander-xcode-built-app root "iphonesimulator")
                  (user-error "No app built for the simulator yet; build it first")))
         (bundle-id (xcommander-app-info app "CFBundleIdentifier"))
         (executable (xcommander-app-info app "CFBundleExecutable")))
    (dolist (simulator simulators)
      (display-buffer
       (xcommander-log--start-simulator simulator bundle-id executable launch)
       '((display-buffer-reuse-window display-buffer-at-bottom)
         (window-height . 0.25))))
    (message "Showing the logs of %s on %s" executable
             (mapconcat (lambda (simulator) (plist-get simulator :name))
                        simulators ", "))))

;;;###autoload
(defun xcommander-log-start ()
  "Launch the current project's app again on the booted simulators, with logs.
The app must be built and installed already, by `xcommander-ios-run'
for example."
  (interactive)
  (xcommander-log-show (xcommander-xcode--root)
                       (or (xcommander-simulator-booted)
                           (user-error "No simulator is booted"))
                       'launch))

(defun xcommander-log--buffers ()
  "Return the log buffers."
  (seq-filter (lambda (buffer)
                (eq (buffer-local-value 'major-mode buffer) 'xcommander-log-mode))
              (buffer-list)))

;;;###autoload
(defun xcommander-log-stop ()
  "Stop showing logs in every log buffer.
The apps keep running."
  (interactive)
  (let ((stopped 0))
    (dolist (buffer (xcommander-log--buffers))
      (with-current-buffer buffer
        (cl-incf stopped (xcommander-log--delete-processes))))
    (message "Stopped %d log process%s" stopped (if (= stopped 1) "" "es"))))

;;;###autoload
(defun xcommander-log-clear ()
  "Empty every log buffer."
  (interactive)
  (dolist (buffer (xcommander-log--buffers))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)))))

(provide 'xcommander-log)
;;; xcommander-log.el ends here
