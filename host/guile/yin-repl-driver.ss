;; The upstream Jolt integer adapter uses the Chez spelling of this operation.
(define logor (@ (guile) logior))

;; The Yin owner requests one line per idle wait. The reader never evaluates
;; a Jolt form. The same mutex protects request, reply and shutdown state.
(define (guile-yin-wake)
  (let ((lock (make-mutex))
        (changed (make-condition-variable))
        (request? #f)
        (pending? #f)
        (reply #f)
        (stopped? #f)
        (input (current-input-port)))
    (define (read-one)
      (let ((line (read-line input)))
        (if (eof-object? line) jolt-nil line)))
    (define (reader)
      (let loop ()
        (let ((read?
               (with-mutex lock
                 (let wait ()
                   (cond (stopped? #f)
                         (request? (set! request? #f) #t)
                         (else (wait-condition-variable changed lock) (wait)))))))
          (when read?
            (let ((line (catch 'system-error read-one (lambda _ jolt-nil))))
              (with-mutex lock
                (set! reply (cons line '()))
                (broadcast-condition-variable changed)))
            (loop)))))
    (let ((thread (call-with-new-thread reader)))
      (lambda (operation . args)
        (case operation
          ((close)
           (with-mutex lock
             (set! stopped? #t)
             (broadcast-condition-variable changed))
           (cancel-thread thread)
           (join-thread thread)
           jolt-nil)
          ((wait)
           (let* ((ms (car args))
                  (on-line (cadr args))
                  (deadline (%deadline-from-timeout (/ ms 1000.0)))
                  (line
                   (with-mutex lock
                     (when (and (procedure? on-line) (not pending?))
                       (set! request? #t)
                       (set! pending? #t)
                       (broadcast-condition-variable changed))
                     (let wait ()
                       (cond
                         ((and reply (procedure? on-line))
                          (let ((line reply))
                            (set! pending? #f)
                            (set! reply #f)
                            line))
                         ((wait-condition-variable changed lock deadline) (wait))
                         (else #f))))))
             (when line (jolt-invoke on-line (car line)))
             (if line #t #f))))))))

(define (guile-yin-close-wake! wake) (wake 'close))
(define (guile-yin-wait-input! wake ms on-line) (wake 'wait ms on-line))

(define (guile-yin-file-kind path follow?)
  (let ((info
          (catch 'system-error
            (lambda () ((if (eq? follow? #t) stat lstat) path))
            (lambda (key . args)
              (let ((errno (system-error-errno (cons key args))))
                (if (or (= errno ENOENT) (= errno ENOTDIR))
                    #f
                    (apply throw key args)))))))
    (keyword #f
      (if info
          (case (stat:type info)
            ((regular) "regular")
            ((directory) "directory")
            ((fifo) "fifo")
            ((symlink) "symlink")
            (else "other"))
          "absent"))))

(define (guile-yin-unsupported-crypto . args)
  (throw-jvm 'UnsupportedOperationException
             "SHA-256 and signed names are unavailable in the Guile Yin session"))

(define %guile-yin-blake3
  (foreign-library-function %jolt-platform-lib "jolt_guile_blake3"
                            #:return-type ffi:void
                            #:arg-types (list '* ffi:size_t '*)))

(define %guile-yin-random
  (foreign-library-function %jolt-platform-lib "jolt_guile_random"
                            #:return-type ffi:int
                            #:arg-types (list '* ffi:size_t)
                            #:return-errno? #t))

;; Guile's generic bytevector and SRFI-4 u8vector share the FFI buffer
;; interface, but only the latter is a Jolt byte array.
(define (guile-yin-blake3 bytes)
  (let ((digest (make-u8vector 32 0)))
    (%guile-yin-blake3 (ffi:bytevector->pointer bytes) (bytevector-length bytes)
                       (ffi:bytevector->pointer digest))
    digest))

(define (guile-yin-random-bytes size)
  (let ((bytes (make-u8vector size 0)))
    (let-values (((status errno)
                  (%guile-yin-random (ffi:bytevector->pointer bytes) size)))
      (unless (zero? status)
        (throw-jvm 'IllegalStateException
                   (format #f "OS entropy unavailable: ~a" (strerror errno)))))
    bytes))

;; Yin uses clojure.core/random-uuid to mint session and stream identities.
(set! jolt-random-bytes guile-yin-random-bytes)
