;; Phase 4 qualifies the public int32 size query.
(define (guile-ffi-refusal name)
  (lambda args
    (throw-jvm 'UnsupportedOperationException
      (string-append name ": user FFI is unsupported on the guile target"))))

;; Pointer bindings validate the address before constructing a procedure.
(define jolt-ffi-function-pointer (guile-ffi-refusal "jolt.ffi/pointer-fn"))

(for-each (lambda (name)
            (def-var! "jolt.ffi" name
              (guile-ffi-refusal (string-append "jolt.ffi/" name))))
  '(
    "read-into!"
    "__read-into!"
    "__read-into-typed!"
    "__write-array-typed"
    "__byte-buffer"
    "free-callable"
    "register-export"
    "__arena-callback"
    "__auto-guard!"
    "__auto-reclaimed"
    "__gc-stall-reporter!"
    "stack-args-correct?"
    "load-native"
    "load-library"
    "loaded?"
    "load-system-library"
    "system-library-candidates"
    "load-failure-note"
    "find-symbol"
    "dlsym-native"
    "defining-libraries"
    "alloc"
    "free"
    "__alloc"
    "__free"
    "__calloc"
    "read"
    "write"
    "__read"
    "__write"
    "copy"
    "__copy"
    "sizeof"
    "__size"
    "__remember-size!"
    "__forget-sizes!"
    "read-array"
    "write-array"
    "__read-array"
    "__write-array"
    "read-bytes"
    "write-bytes"
    "__read-bytes"
    "__write-bytes"
    "null?"
    "null"
    "ptr->string"
    "string->ptr"
    "__string->ptr"
    "__utf8-length"
))

;; The fixed-signature emitter probes scoped libraries before the by-name path.
;; This profile has no public loaded-library registry.
(define (jolt-ffi-dlsym-native name) #f)

(define-syntax jolt-ffi-native-error-procedure
  (syntax-rules ()
    ((_ (convention ...) name arguments result)
     (sa-foreign-procedure-native-error name arguments result))))

(define %jolt-sizeof-int32
  (foreign-library-function %jolt-platform-lib "jolt_guile_sizeof_int32"
                            #:return-type ffi:size_t
                            #:arg-types '()))

(def-var! "jolt.ffi" "__sizeof"
  (lambda (type)
    (if (eq? type (keyword #f "int32"))
        (%jolt-sizeof-int32)
        ((guile-ffi-refusal "jolt.ffi/sizeof") type))))
