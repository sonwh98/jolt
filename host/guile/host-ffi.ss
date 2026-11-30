(define (guile-ffi-refusal name)
  (lambda args
    (throw-jvm 'UnsupportedOperationException
      (string-append name ": unsupported on the guile target"))))

(for-each (lambda (name)
            (def-var! "jolt.ffi" name
              (guile-ffi-refusal (string-append "jolt.ffi/" name))))
  '(
    "__read-into-typed!"
    "__write-array-typed"
    "__byte-buffer"
    "register-export"
    "__auto-guard!"
    "__auto-reclaimed"
    "__gc-stall-reporter!"
    "stack-args-correct?"
    "load-system-library"
    "system-library-candidates"
    "load-failure-note"
))

(define (jolt-ffi-function-pointer ptr)
  (let ((address (if (jolt-nil? ptr) 0 (jnum->exact ptr))))
    (if (zero? address)
        (throw-jvm 'NullPointerException "jolt.ffi: null C function pointer")
        address)))

(define jolt-ffi-dlsym-native %guile-ffi-loaded-symbol)

(define-syntax jolt-ffi-native-error-procedure
  (syntax-rules (__collect_safe)
    ((_ () name arguments result)
     (sa-foreign-procedure-native-error name arguments result))
    ((_ (__collect_safe) name arguments result)
     (sa-foreign-procedure-native-error name arguments result))
    ((_ convention name arguments result)
     (throw-jvm 'UnsupportedOperationException
       "jolt.ffi/foreign-fn: variadic and by-value signatures are unsupported on the guile target"))))

(define (jolt-ffi-string->c x)
  (cond ((jolt-nil? x) #f)
        ((string? x) x)
        (else (throw-jvm 'IllegalArgumentException "jolt.ffi: expected a string or nil"))))

(define (jolt-ffi-c->string x) (or x jolt-nil))
(define (jolt-ffi-bool->c x) (if (jolt-truthy? x) 1 0))
(define (jolt-ffi-c->bool x) (not (zero? x)))
(define (jolt-ffi-float->c x) (if (jfloat? x) (jfloat-fl x) x))

(define (jolt-ffi-string-arg x)
  (let ((str (jolt-ffi-string->c x)))
    (and str (r6bv:string->utf8 (string-append str (string #\nul))))))

(define (%guile-ffi-load-library . args)
  (let* ((spec (if (pair? args) (car args) jolt-nil))
         (darwin? (string=? (utsname:sysname (uname)) "Darwin"))
         (name (if (jolt-map? spec)
                   (jolt-get-dispatch spec (keyword #f (if darwin? "darwin" "linux"))
                     (if darwin? (jolt-get-dispatch spec (keyword #f "mac") jolt-nil) jolt-nil))
                   spec)))
    (cond
      ((jolt-nil? spec) jolt-nil)
      ((jolt-nil? name)
       (throw-jvm 'IllegalArgumentException
         "jolt.ffi/load-library: no candidate for the running platform"))
      (else
       (let loop ((paths (if (pvec? name) (seq->list (jolt-seq name)) (list name)))
                  (errors '()))
         (if (null? paths)
             (throw-jvm 'IllegalArgumentException
               (format #f "jolt.ffi/load-library: cannot load ~s: ~s" name (reverse errors)))
             (let ((path (car paths)))
               (catch #t
                 (lambda ()
                   (sa-load-shared-object path)
                   (jolt-hash-map (keyword #f "path") path))
                 (lambda (key . args)
                   (loop (cdr paths) (cons (list path key args) errors)))))))))))

(define %guile-ffi-find-symbol
  (case-lambda
    ((name)
     (let ((pointer (or (jolt-ffi-dlsym-native name)
                        (false-if-exception (%guile-ffi-address name)))))
       (if pointer (ffi:pointer-address pointer) jolt-nil)))
    ((library name)
     (if (jolt-nil? library)
         (%guile-ffi-find-symbol name)
         (let* ((path (jolt-get-dispatch library (keyword #f "path") jolt-nil))
                (handle (with-mutex %guile-ffi-library-mutex
                          (assoc-ref %guile-ffi-libraries path))))
           (unless handle
             (throw-jvm 'IllegalArgumentException "jolt.ffi/find-symbol: no handle for this library"))
           (let ((pointer (%guile-ffi-symbol handle name)))
             (if pointer (ffi:pointer-address pointer) jolt-nil)))))))

(define (%guile-ffi-memory-type type)
  (let* ((name (string->symbol (keyword-t-name type)))
         (alias (assq-ref '((int8 . integer-8) (i8 . integer-8)
                           (uint8 . unsigned-8) (u8 . unsigned-8) (byte . unsigned-8)
                           (int16 . integer-16) (short . integer-16)
                           (uint16 . unsigned-16) (ushort . unsigned-16)
                           (int32 . integer-32) (uint32 . unsigned-32)
                           (int64 . integer-64) (uint64 . unsigned-64)
                           (uint . unsigned-int) (ulong . unsigned-long)
                           (pointer . void*) (bool . unsigned-8)) name)))
    (or alias name)))

(define (%guile-ffi-sizeof type)
  (sa-foreign-sizeof (%guile-ffi-memory-type type)))

(define (%guile-ffi-read addr type offset)
  (let ((type-name (string->symbol (keyword-t-name type)))
        (addr (jnum->exact addr))
        (offset (jnum->exact offset)))
    (if (eq? type-name 'string)
        (%guile-ffi-address-to-string (+ addr offset))
        (let ((value (sa-foreign-ref (%guile-ffi-memory-type type) addr offset)))
          (case type-name
            ((bool) (jolt-ffi-c->bool value))
            ((float) (make-jfloat value))
            (else value))))))

(define (%guile-ffi-write addr type value offset)
  (let ((address (jnum->exact addr))
        (offset (jnum->exact offset)))
    (case (string->symbol (keyword-t-name type))
      ((string)
       (let ((bytes (jolt-ffi-string-arg value)))
         (if bytes
             (sa-foreign-bytes-set! (+ address offset) bytes (r6bv:bytevector-length bytes))
             (sa-foreign-set! 'unsigned-8 address offset 0))))
      ((bool) (sa-foreign-set! 'unsigned-8 address offset (jolt-ffi-bool->c value)))
      ((float double)
       (sa-foreign-set! (%guile-ffi-memory-type type) address offset (jolt-ffi-float->c value)))
      (else (sa-foreign-set! (%guile-ffi-memory-type type) address offset (jnum->exact value)))))
  jolt-nil)

(define %guile-ffi-read-public
  (case-lambda ((p type) (%guile-ffi-read p type 0))
               ((p type offset) (%guile-ffi-read p type offset))))

(define %guile-ffi-write-public
  (case-lambda ((p type value) (%guile-ffi-write p type value 0))
               ((p type value offset) (%guile-ffi-write p type value offset))))

(define %guile-ffi-sizes (make-hash-table))
(define %guile-ffi-sizes-mutex (make-mutex))

(define (%guile-ffi-remember-size address size)
  (with-mutex %guile-ffi-sizes-mutex
    (hashv-set! %guile-ffi-sizes (jnum->exact address) size))
  address)

(define (%guile-ffi-forget-sizes addresses)
  (with-mutex %guile-ffi-sizes-mutex
    (for-each (lambda (address) (hashv-remove! %guile-ffi-sizes (jnum->exact address)))
              (seq->list (jolt-seq addresses))))
  jolt-nil)

(define (%guile-ffi-read-array address count)
  (let* ((n (jnum->exact count))
         (bytes (make-u8vector n 0)))
    (sa-foreign-bytes-ref! (jnum->exact address) bytes n)
    bytes))

(define (%guile-ffi-array-copy address bytes offset count into-array?)
  (let ((index (jnum->exact offset))
        (n (jnum->exact count)))
    (unless (and (r6bv:bytevector? bytes) (<= 0 index) (<= 0 n)
                 (<= (+ index n) (bytevector-length bytes)))
      (throw-jvm 'IllegalArgumentException "jolt.ffi: byte transfer range outside the array"))
    (unless (zero? n)
      (let ((native (ffi:make-pointer (jnum->exact address)))
            (buffer (ffi:bytevector->pointer bytes index)))
        (if into-array?
            (%guile-ffi-move buffer native n)
            (%guile-ffi-move native buffer n))))
    (keep-live bytes)
    n))

(define %guile-ffi-write-array
  (case-lambda
    ((address bytes)
     (%guile-ffi-array-copy address bytes 0 (bytevector-length bytes) #f))
    ((address bytes index length)
     (%guile-ffi-array-copy address bytes index length #f))))

(define (%guile-ffi-read-bytes address count)
  (let ((bytes (%guile-ffi-read-array address count)))
    (or (false-if-exception (r6bv:utf8->string bytes))
        (list->string (map integer->char (u8vector->list bytes))))))

(define (%guile-ffi-write-bytes address text)
  (when (jolt-nil? text)
    (throw-jvm 'IllegalArgumentException "jolt.ffi/write-bytes: value is nil"))
  (let ((bytes (r6bv:string->utf8 (jolt-str text))))
    (%guile-ffi-array-copy address bytes 0 (bytevector-length bytes) #f)))

(define (%guile-ffi-null? address)
  (and (number? address) (zero? (jnum->exact address))))

(define (%guile-ffi-address-to-string address)
  (if (or (jolt-nil? address) (%guile-ffi-null? address))
      jolt-nil
      (ffi:pointer->string (ffi:make-pointer (jnum->exact address)) -1 "UTF-8")))

(define (%guile-ffi-free-public address)
  (unless (or (jolt-nil? address) (%guile-ffi-null? address))
    (let ((number (jnum->exact address)))
      (with-mutex %guile-ffi-sizes-mutex
        (hashv-remove! %guile-ffi-sizes number))
      (sa-foreign-free number)))
  jolt-nil)

(define (%guile-ffi-calloc count)
  (let* ((size (jnum->exact count))
         (address (sa-foreign-alloc size)))
    (sa-foreign-zero! address size)
    address))

(define (%guile-ffi-copy source dest size)
  (unless (zero? size)
    (%guile-ffi-move (ffi:make-pointer (jnum->exact dest))
                     (ffi:make-pointer (jnum->exact source)) (jnum->exact size)))
  jolt-nil)

(define (%guile-ffi-string-to-address str)
  (if (jolt-nil? str)
      0
      (let* ((bytes (if (u8vector? str) str (r6bv:string->utf8 (jolt-str str))))
             (length (r6bv:bytevector-length bytes))
             (address (sa-foreign-alloc (+ length 1))))
        (sa-foreign-bytes-set! address bytes length)
        (sa-foreign-set! 'unsigned-8 address length 0)
        address)))

(for-each
  (lambda (entry) (def-var! "jolt.ffi" (car entry) (cdr entry)))
  `(("free-callable" . ,(lambda (addr) (%guile-free-callable (jnum->exact addr))))
    ("load-library" . ,%guile-ffi-load-library)
    ("load-native" . ,%guile-ffi-load-library)
    ("loaded?" . ,(lambda (path)
                  (with-mutex %guile-ffi-library-mutex
                    (and (assoc-ref %guile-ffi-libraries path) #t))))
    ("find-symbol" . ,%guile-ffi-find-symbol)
    ("dlsym-native" . ,(lambda (sym)
                        (let ((ptr (jolt-ffi-dlsym-native sym)))
                          (if ptr (ffi:pointer-address ptr) jolt-nil))))
    ("defining-libraries" . ,(lambda (sym)
                              (make-pvec (list->vector (map car (%guile-ffi-definers sym))))))
    ("alloc" . ,sa-foreign-alloc) ("__alloc" . ,sa-foreign-alloc)
    ("free" . ,%guile-ffi-free-public) ("__free" . ,%guile-ffi-free-public)
    ("__calloc" . ,%guile-ffi-calloc)
    ("read" . ,%guile-ffi-read-public) ("__read" . ,%guile-ffi-read-public)
    ("write" . ,%guile-ffi-write-public) ("__write" . ,%guile-ffi-write-public)
    ("__size" . ,(lambda (address)
                   (with-mutex %guile-ffi-sizes-mutex
                     (hashv-ref %guile-ffi-sizes (jnum->exact address) 0))))
    ("__remember-size!" . ,%guile-ffi-remember-size)
    ("__forget-sizes!" . ,%guile-ffi-forget-sizes)
    ("__read-into!" . ,(lambda (address array offset length)
                         (%guile-ffi-array-copy address array offset length #t)))
    ("read-array" . ,%guile-ffi-read-array) ("__read-array" . ,%guile-ffi-read-array)
    ("write-array" . ,%guile-ffi-write-array) ("__write-array" . ,%guile-ffi-write-array)
    ("read-bytes" . ,%guile-ffi-read-bytes) ("__read-bytes" . ,%guile-ffi-read-bytes)
    ("write-bytes" . ,%guile-ffi-write-bytes) ("__write-bytes" . ,%guile-ffi-write-bytes)
    ("copy" . ,%guile-ffi-copy) ("__copy" . ,%guile-ffi-copy)
    ("sizeof" . ,%guile-ffi-sizeof) ("__sizeof" . ,%guile-ffi-sizeof)
    ("null?" . ,%guile-ffi-null?) ("null" . 0)
    ("ptr->string" . ,%guile-ffi-address-to-string)
    ("string->ptr" . ,%guile-ffi-string-to-address)
    ("__string->ptr" . ,%guile-ffi-string-to-address)
    ("__utf8-length" . ,(lambda (str) (r6bv:bytevector-length (r6bv:string->utf8 str))))))
