;; Probe the OpenSSL 3 SONAME first on Linux. Resolve a safe absolute image
;; on Darwin before loading it into the runtime.
(define %guile-crypto-symbols
  '("EVP_sha256" "EVP_Digest" "EVP_PKEY_new_raw_private_key_ex"
    "EVP_PKEY_new_raw_public_key_ex" "EVP_PKEY_free" "EVP_PKEY_get_raw_public_key" "EVP_MD_CTX_new"
    "EVP_MD_CTX_free" "EVP_DigestSignInit" "EVP_DigestSign"
    "EVP_DigestVerifyInit" "EVP_DigestVerify"))

(define %guile-crypto-source-dir (canonicalize-path %jolt-guile-dir))

(define (%guile-crypto-probe program . args)
  (false-if-exception
    (let* ((popen (resolve-interface '(ice-9 popen)))
           (open-pipe* (module-ref popen 'open-pipe*))
           (close-pipe (module-ref popen 'close-pipe))
           (watchdog (string-append %guile-crypto-source-dir "/witnesses/watchdog.sh"))
           (port (apply open-pipe* OPEN_READ "sh" watchdog "15" program args))
           (result (read-line port))
           (status (close-pipe port)))
      (and (zero? status) (string? result) (string-prefix? "/" result) result))))

(define (%guile-crypto-candidate name)
  (let ((library (false-if-exception (load-foreign-library name))))
    (and library
         (for-all (lambda (symbol) (%guile-ffi-symbol library symbol)) %guile-crypto-symbols)
         library)))

(define (%guile-darwin-crypto)
  (let* ((brew (%guile-crypto-probe "brew" "--prefix" "openssl@3"))
         (prefix (or brew "/opt/homebrew/opt/openssl@3")))
    (or (%guile-crypto-candidate (string-append prefix "/lib/libcrypto.3.dylib"))
        (%guile-crypto-candidate "/usr/local/opt/openssl@3/lib/libcrypto.3.dylib")
        (let ((path (%guile-crypto-probe (or (getenv "JOLT_GUILE") "guile")
                      "--no-auto-compile" "-s"
                      (string-append %guile-crypto-source-dir "/crypto-probe.scm"))))
          (and path (%guile-crypto-candidate path))))))

(define %guile-crypto
  (delay
    (if (string=? (utsname:sysname (uname)) "Darwin")
        (%guile-darwin-crypto)
        (exists %guile-crypto-candidate '("libcrypto.so.3" "libcrypto" "crypto")))))

(define (%guile-crypto-function name result args)
  (let ((library (force %guile-crypto)))
    (unless library
      (throw-jvm 'UnsupportedOperationException
        "Guile crypto requires OpenSSL 3 libcrypto with SHA-256 and Ed25519 EVP support"))
    (foreign-library-function library name #:return-type result #:arg-types args)))

(define (guile-sha256 message)
  (let* ((digest (%guile-crypto-function "EVP_Digest" ffi:int
                                        (list '* ffi:size_t '* '* '* '*)))
         (md (%guile-crypto-function "EVP_sha256" '* '()))
         (out (make-u8vector 32 0))
         (length (make-bytevector 4 0))
         (rc (digest (ffi:bytevector->pointer message) (bytevector-length message)
                     (ffi:bytevector->pointer out) (ffi:bytevector->pointer length)
                     (md) ffi:%null-pointer)))
    (keep-live message)
    (unless (and (= rc 1) (= 32 (r6bv:bytevector-u32-native-ref length 0)))
      (error 'guile-sha256 "EVP_Digest failed" rc))
    out))

(define (%guile-with-ed25519 key private? proc)
  (unless (= 32 (bytevector-length key))
    (throw-jvm 'IllegalArgumentException "Guile Ed25519 keys must contain 32 bytes"))
  (let* ((make-key (%guile-crypto-function
                     (if private? "EVP_PKEY_new_raw_private_key_ex"
                                  "EVP_PKEY_new_raw_public_key_ex")
                     '* (list '* '* '* '* ffi:size_t)))
         (free-key (%guile-crypto-function "EVP_PKEY_free" ffi:void '(*)))
         (make-context (%guile-crypto-function "EVP_MD_CTX_new" '* '()))
         (free-context (%guile-crypto-function "EVP_MD_CTX_free" ffi:void '(*)))
         (null ffi:%null-pointer)
         (kind (ffi:string->pointer "ED25519"))
         (pkey (make-key null kind null (ffi:bytevector->pointer key) 32)))
    (keep-live key)
    (keep-live kind)
    (when (ffi:null-pointer? pkey)
      (error 'guile-ed25519 "EVP raw key construction failed"))
    (dynamic-wind
      (lambda () #t)
      (lambda ()
        (let ((ctx (make-context)))
          (when (ffi:null-pointer? ctx)
            (error 'guile-ed25519 "EVP_MD_CTX_new failed"))
          (dynamic-wind
            (lambda () #t)
            (lambda () (proc ctx pkey))
            (lambda () (free-context ctx)))))
      (lambda () (free-key pkey)))))

(define (%guile-ed25519-init name ctx pkey)
  (let* ((init (%guile-crypto-function name ffi:int '(* * * * *)))
         (null ffi:%null-pointer)
         (rc (init ctx null null null pkey)))
    (unless (= rc 1) (error 'guile-ed25519 name rc))))

(define (guile-ed25519-sign key message)
  (%guile-with-ed25519 key #t
    (lambda (ctx pkey)
      (%guile-ed25519-init "EVP_DigestSignInit" ctx pkey)
      (let* ((sign (%guile-crypto-function "EVP_DigestSign" ffi:int (list '* '* '* '* ffi:size_t)))
             (signature (make-u8vector 64 0))
             (length (ffi:make-c-struct (list ffi:size_t) '(64)))
             (rc (sign ctx (ffi:bytevector->pointer signature) length
                       (ffi:bytevector->pointer message) (bytevector-length message))))
        (keep-live message)
        (unless (and (= rc 1) (= 64 (car (ffi:parse-c-struct length (list ffi:size_t)))))
          (error 'guile-ed25519 "EVP_DigestSign failed" rc))
        signature))))

(define (guile-ed25519-verify key message signature)
  (and (= 64 (bytevector-length signature))
       (%guile-with-ed25519 key #f
         (lambda (ctx pkey)
           (%guile-ed25519-init "EVP_DigestVerifyInit" ctx pkey)
           (let* ((verify (%guile-crypto-function "EVP_DigestVerify" ffi:int
                                                   (list '* '* ffi:size_t '* ffi:size_t)))
                  (rc (verify ctx (ffi:bytevector->pointer signature) 64
                              (ffi:bytevector->pointer message) (bytevector-length message))))
             (keep-live message)
             (keep-live signature)
             (when (< rc 0) (error 'guile-ed25519 "EVP_DigestVerify failed" rc))
             (= rc 1))))))

(define (guile-ed25519-public-key key)
  (%guile-with-ed25519 key #t
    (lambda (_ctx pkey)
      (let* ((get-key (%guile-crypto-function "EVP_PKEY_get_raw_public_key" ffi:int '(* * *)))
             (public-key (make-u8vector 32 0))
             (length (ffi:make-c-struct (list ffi:size_t) '(32)))
             (rc (get-key pkey (ffi:bytevector->pointer public-key) length)))
        (unless (and (= rc 1) (= 32 (car (ffi:parse-c-struct length (list ffi:size_t)))))
          (error 'guile-ed25519 "EVP_PKEY_get_raw_public_key failed" rc))
        public-key))))

(define (guile-crypto-library-path)
  (let* ((library (force %guile-crypto))
         (symbol (and library (%guile-ffi-symbol library "EVP_sha256")))
         (types '(* * * *))
         (info (ffi:make-c-struct types (make-list 4 ffi:%null-pointer)))
         (dladdr (%guile-libc "dladdr" ffi:int '(* *))))
    (and symbol
         (not (zero? (dladdr symbol info)))
         (ffi:pointer->string (car (ffi:parse-c-struct info types))))))
