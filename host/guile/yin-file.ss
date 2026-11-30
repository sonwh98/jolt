(use-modules ((rnrs io ports) #:select (get-bytevector-n! put-bytevector))
             ((rnrs bytevectors) #:select (bytevector-copy! bytevector-s32-ref bytevector-s32-set!)))

(define %guile-yin-lock-file
  (foreign-library-function %jolt-platform-lib "jolt_guile_lock_file"
                            #:return-type ffi:int #:arg-types (list ffi:int)
                            #:return-errno? #t))

(define (guile-yin-file-call thunk)
  (catch 'system-error thunk
    (lambda (key . args)
      (throw-jvm 'IOException
                 (apply format #f (cadr args) (caddr args))))))

(define (guile-yin-on-errno errno thunk alternative)
  (catch 'system-error thunk
    (lambda (key . args)
      (if (= errno (system-error-errno (cons key args)))
          (alternative)
          (apply throw key args)))))

(define (guile-yin-open-regular path flags mode)
  (let ((port (open path (logior flags O_NONBLOCK O_CLOEXEC) mode)))
    (catch #t
      (lambda ()
        (unless (eq? 'regular (stat:type (stat port)))
          (throw-jvm 'IOException (string-append "Not a regular file: " path)))
        (setvbuf port 'none)
        port)
      (lambda (key . args)
        (close-port port)
        (apply throw key args)))))

(define (guile-yin-open-log path)
  (guile-yin-file-call
    (lambda () (guile-yin-open-regular path (logior O_CREAT O_RDWR O_NOFOLLOW) #o666))))

(define (guile-yin-log-length port)
  (guile-yin-file-call (lambda () (stat:size (stat port)))))

(define (guile-yin-copy-bytes bytes size)
  (let ((copy (make-u8vector size)))
    (bytevector-copy! bytes 0 copy 0 size)
    copy))

(define (guile-yin-log-read port offset length)
  (guile-yin-file-call
    (lambda ()
      (let* ((size (jnum->exact length))
             (bytes (make-u8vector size)))
        (seek port (jnum->exact offset) SEEK_SET)
        (unless (or (zero? size) (equal? size (get-bytevector-n! port bytes 0 size)))
          (throw-jvm 'IOException "Content log ended before the requested bytes"))
        bytes))))

(define (guile-yin-log-read-s32be port offset)
  (bytevector-s32-ref (guile-yin-log-read port offset 4) 0 'big))

(define (guile-yin-log-truncate port size)
  (guile-yin-file-call (lambda () (truncate-file port (jnum->exact size)) jolt-nil)))

(define (guile-yin-log-append port bytes)
  (guile-yin-file-call
    (lambda ()
      (let ((size (u8vector-length bytes))
            (prefix (make-u8vector 4)))
        (when (> size 2147483647)
          (throw-jvm 'IOException "Content log frame exceeds the signed 32-bit length"))
        (bytevector-s32-set! prefix 0 size 'big)
        (seek port 0 SEEK_END)
        (put-bytevector port prefix)
        (put-bytevector port bytes)
        jolt-nil))))

(define (guile-yin-log-sync port)
  (guile-yin-file-call (lambda () (force-output port) (fsync port) jolt-nil)))

(define (guile-yin-log-close port)
  (guile-yin-file-call (lambda () (close-port port) jolt-nil)))

(define (guile-yin-identity info)
  (cons (stat:dev info) (stat:ino info)))

(define (guile-yin-file-identity fd)
  (guile-yin-file-call
    (lambda ()
      (let ((identity (guile-yin-identity (stat (jnum->exact fd)))))
        (jolt-vector (car identity) (cdr identity))))))

;; POSIX record locks are process-owned. Avoid opening a second descriptor
;; for a held inode because closing either descriptor releases its lock.
(define %guile-yin-locks (make-hash-table))
(define %guile-yin-lock-mutex (make-mutex))

(define (guile-yin-lock-file path)
  (guile-yin-file-call
    (lambda ()
      (with-mutex %guile-yin-lock-mutex
        (let ((identity (guile-yin-on-errno ENOENT
                          (lambda () (guile-yin-identity (stat path)))
                          (lambda () #f))))
          (if (and identity (hash-ref %guile-yin-locks identity))
              (keyword #f "held")
              (let ((port (guile-yin-open-regular path (logior O_CREAT O_RDWR O_NOFOLLOW) #o600)))
                (catch #t
                  (lambda ()
                    (let-values (((status errno) (%guile-yin-lock-file (fileno port))))
                      (cond
                        ((zero? status)
                         (let ((id (guile-yin-identity (stat port))))
                           (hash-set! %guile-yin-locks id port)
                           (cons id port)))
                        ((or (= errno EAGAIN) (= errno EACCES))
                         (close-port port)
                         (keyword #f "held"))
                        (else (throw-jvm 'IOException
                                         (format #f "Cannot lock ~a: ~a" path (strerror errno)))))))
                  (lambda (key . args)
                    (close-port port)
                    (apply throw key args))))))))))

(define (guile-yin-unlock-file lock)
  (guile-yin-file-call
    (lambda ()
      (with-mutex %guile-yin-lock-mutex
        (hash-remove! %guile-yin-locks (car lock))
        (close-port (cdr lock)))
      jolt-nil)))

(define guile-yin-classify guile-yin-file-kind)

(define (guile-yin-realpath path)
  (guile-yin-file-call (lambda () (canonicalize-path path))))

(define (guile-yin-rename-file from to)
  (guile-yin-file-call (lambda () (rename-file from to) jolt-nil)))

(define (guile-yin-sync-dir path)
  (guile-yin-file-call
    (lambda ()
      (let ((port (open path (logior O_RDONLY O_DIRECTORY O_CLOEXEC))))
        (dynamic-wind (lambda () #f)
                      (lambda () (fsync port) jolt-nil)
                      (lambda () (close-port port)))))))

(define (guile-yin-read-file path limit)
  (guile-yin-file-call
    (lambda ()
      (let* ((bounded? (not (jolt-nil? limit)))
             (kind (guile-yin-classify path #f)))
        (cond
          ((eq? kind (keyword #f "absent")) kind)
          ((not (eq? (guile-yin-classify path #t) (keyword #f "regular")))
           (keyword #f "not-regular"))
          (else
           (let ((port (guile-yin-open-regular path O_RDONLY 0)))
             (dynamic-wind
               (lambda () #f)
               (lambda ()
                 (let* ((size (stat:size (stat port)))
                        (n (if bounded? (min size (+ 1 (jnum->exact limit))) size))
                        (bytes (make-u8vector n))
                        (count (if (zero? n) 0 (get-bytevector-n! port bytes 0 n))))
                   (cond ((equal? count n) bytes)
                         ((eof-object? count) (make-u8vector 0))
                         (else (guile-yin-copy-bytes bytes count)))))
               (lambda () (close-port port))))))))))

(define (guile-yin-write-new path bytes private?)
  (guile-yin-file-call
    (lambda ()
      (let* ((open-new (lambda ()
                         (guile-yin-open-regular path (logior O_WRONLY O_CREAT O_EXCL)
                                                (if private? #o600 #o666))))
             (port (if private? (guile-yin-on-errno EEXIST open-new (lambda () #f)) (open-new))))
        (if port
            (dynamic-wind
              (lambda () #f)
              (lambda () (put-bytevector port bytes) (guile-yin-log-sync port))
              (lambda () (close-port port)))
            (keyword #f "exists"))))))
