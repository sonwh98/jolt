;; Run from the Jolt root. Load the runtime and native helper before chdir.
(unless (and (pair? (cdr (command-line)))
             (file-exists? (string-append (cadr (command-line))
                                          "/src/cljc/yin/repl/main.cljc")))
  (format (current-error-port) "usage: guile -s host/guile/yin-repl-main.ss DATOMWORLD_ROOT [Yin arguments...]\n")
  (exit 2))
(unless (string=? (version) "3.0.11")
  (error "Yin requires GNU Guile 3.0.11" (version)))
(setenv "JOLT_GUILE_PROFILE" "full")
(primitive-load (canonicalize-path "host/guile/boot.ss"))
(load "host/guile/source-loader.ss")
(load "host/guile/yin-repl-driver.ss")
(load "host/guile/yin-file.ss")
(load "host/guile/yin-udp.ss")

(define (guile-yin-report key . args)
  (format (current-error-port) "yin.repl startup failed: ")
  (let* ((value (and (eq? key '%exception) (pair? args)
                     (jolt-unwrap-throw (car args))))
         (message (and value (jolt-throwable-message value))))
    (if (string? message)
        (format (current-error-port) "~a\n" message)
        (print-exception (current-error-port) #f key args)))
  (exit 1))

(define (guile-yin-launch entry extra-roots)
  (catch #t
    (lambda ()
      (define repo (getcwd))
      (define root (canonicalize-path (cadr (command-line))))
      (define load-ns
        (guile-install-source-loader!
          (append extra-roots
            (source-yin-roots (lambda (dir base) (string-append base "/" dir))
                            "host/guile/yin" repo root))
          '("clojure.core")))
      (format (current-error-port) "jolt-target: ~a\n"
              (keyword-t-name ((var-deref "jolt.backend-scheme.session" "target"))))
      (force-output (current-error-port))
      (chdir root)
      (load-ns entry #f)
      (def-var! "yin.repl" "host-text" (string-append "Host: jolt / Guile " (version)))
      (apply jolt-invoke (var-deref entry "-main") (cddr (command-line))))
    guile-yin-report))
