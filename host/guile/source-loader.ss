(load "host/source-resolver.ss")

(define (guile-source-scheme-eval text)
  (call-with-input-string (jolt-need-string text)
    (lambda (port)
      (let loop ((result jolt-nil))
        (let ((form (read port)))
          (if (eof-object? form)
              result
              (loop (eval form (jolt-boot-module)))))))))

(define (guile-install-source-loader! roots booted)
  (define loaded (make-hash-table))
  (define (regular-file? path)
    (let ((info (stat path #f)))
      (and info (eq? 'regular (stat:type info)))))
  (define (load-ns name force?)
    (when force?
      (throw-jvm 'UnsupportedOperationException
                 "namespace reload is unsupported on the guile source loader"))
    (unless (member name booted)
      (case (hash-ref loaded name)
        ((ready) #f)
        ((loading)
         (throw-jvm 'IllegalStateException (string-append "Cyclic namespace load: " name)))
        ((failed)
         (throw-jvm 'IllegalStateException (string-append "Earlier namespace load failed: " name)))
        (else
         (let ((file (source-find-file roots name regular-file?)))
           (unless file
             (throw-jvm 'FileNotFoundException (string-append "No source for namespace: " name)))
           (hash-set! loaded name 'loading)
           (when (getenv "JOLT_TRACE_SOURCE")
             (format (current-error-port) "[~as] load ~a\n" (car (gettimeofday)) name)
             (force-output (current-error-port)))
           (guard (e (#t (hash-set! loaded name 'failed) (raise e)))
             (jolt-with-ns-bound
               (lambda ()
                 (parameterize ((rdr-read-features (cons "guile" (rdr-read-features))))
                   (jolt-eval-string (call-with-input-file file get-string-all) file))
                 (unless (string=? name (chez-current-ns))
                   (throw-jvm 'IllegalStateException
                              (string-append file ": expected namespace " name)))))
             (when (getenv "JOLT_TRACE_SOURCE")
               (format (current-error-port) "[~as] ready ~a\n" (car (gettimeofday)) name)
               (force-output (current-error-port)))
             (hash-set! loaded name 'ready)))))))
  (set-ns-load-target! load-ns)
  (set-ns-with-load-opts!
    (lambda (flags proceed)
      (unless (null? flags)
        (throw-jvm 'UnsupportedOperationException
                   (string-append "require option is unsupported on the guile source loader: :"
                                  (car flags))))
      (proceed #f)))
  (def-var! "jolt.host" "scheme-eval-string" guile-source-scheme-eval)
  (def-var! "clojure.core" "require" jolt-require)
  (def-var! "clojure.core" "use" jolt-use)
  load-ns)
