(primitive-load "host/guile/boot.ss")
(load "host/guile/source-loader.ss")
(load "host/guile/yin-repl-driver.ss")

(define (check label value expected)
  (unless (equal? value expected)
    (error 'guileffi label 'actual value 'expected expected))
  (format #t "guileffi: ~a = ~s~%" label value)
  (force-output))

(define (ce text) (jolt-eval-string text))
(define (public label text expected)
  (check label (jolt-pr-readable (ce text)) expected))

(define (refusal label text message)
  (check label (ce (string-append "(try " text " (catch Exception e (ex-message e)))"))
         message))

(define (error-includes label text fragment)
  (let ((message (ce (string-append "(try " text " (catch Exception e (ex-message e)))"))))
    (check label (and (string? message) (and (string-contains message fragment) #t)) #t)))

(define (quote-path path) (object->string path))
(define a (quote-path (getenv "JOLT_GUILE_FFI_FIXTURE_A")))
(define b (quote-path (getenv "JOLT_GUILE_FFI_FIXTURE_B")))
(define broken (quote-path (getenv "JOLT_GUILE_FFI_FAILED_FIXTURE")))

(guile-install-source-loader!
  '(("host/yin" ".jolt") ("stdlib" ".jolt" ".cljc" ".clj"))
  '("clojure.core"))
(ce "(require '[jolt.ffi :as ffi])")
(ce (string-append "(def lib-a (ffi/load-library " a ")) (def lib-b (ffi/load-library " b "))"))
(public "named fixed signature" "((ffi/cfn \"abs\" [:int] :int) -41)" "41")
(public "signed 8-bit" "((ffi/cfn \"fixture_i8\" [:int8] :int8) -128)" "-128")
(public "signed 16-bit" "((ffi/cfn \"fixture_i16\" [:int16] :int16) -32768)" "-32768")
(public "signed 64-bit" "((ffi/cfn \"fixture_i64\" [:int64] :int64) -9223372036854775808)"
        "-9223372036854775808")
(public "unsigned 64-bit" "((ffi/cfn \"fixture_u64\" [:uint64] :uint64) 18446744073709551615N)"
        "18446744073709551615N")
(public "float and double" "((ffi/cfn \"fixture_float_double\" [:float :double] :double) -3.5 0.25)"
        "-3.25")
(public "one-byte C bool" "(let [flip (ffi/cfn \"fixture_bool\" [:bool] :bool)] [(flip true) (flip false)])"
        "[false true]")
(public "pointer argument and result"
  "(let [p (ffi/alloc 1) echo (ffi/cfn \"fixture_pointer\" [:pointer] :pointer)]
     (try [(= p (echo p)) (echo 0)] (finally (ffi/free p))))"
  "[true 0]")
(public "UTF-8 argument" "((ffi/cfn \"strlen\" [:string] :size_t) \"é\")" "2")
(public "scoped symbols resolve separately"
        "(let [invoke (ffi/pointer-fn [] :int32)]
           [(invoke (ffi/find-symbol lib-a \"fixture_collision\"))
            (invoke (ffi/find-symbol lib-b \"fixture_collision\"))])"
        "[11 22]")
(check "adapter entry probe sees registered handles" (sa-foreign-entry? "fixture_collision") #t)
(check "adapter entry probe for absent symbol is false" (sa-foreign-entry? "fixture_not_present") #f)
(check "adapter requiring an entry follows declaration order"
       (sa-foreign-entry-address "fixture_collision")
       (ce "(ffi/find-symbol lib-a \"fixture_collision\")"))
(public "missing scoped symbol" "(ffi/find-symbol lib-a \"fixture_not_present\")" "nil")
(error-includes "missing named symbol" "((ffi/cfn \"fixture_not_present\" [] :int32))"
                "fixture_not_present")
(error-includes "missing library" "(ffi/load-library \"/no/jolt/libfixture\")" "/no/jolt/libfixture")
(error-includes "missing dependency and loader cause"
                (string-append "(ffi/load-library " broken ")") "libremoved")
(refusal "null function pointer" "((ffi/pointer-fn [] :int32) 0)"
         "jolt.ffi: null C function pointer")
(refusal "variadic signature" "(ffi/cfn \"printf\" [:string :&] :int)"
         "jolt.ffi/foreign-fn: variadic and by-value signatures are unsupported on the guile target")
(check "adapter variadic backstop"
       (guard (e (#t (jolt-throwable-message (jolt-unwrap-throw e))))
         (jolt-ffi-native-error-procedure (__varargs) "printf" (string) int))
       "jolt.ffi/foreign-fn: variadic and by-value signatures are unsupported on the guile target")
(refusal "layout" "(ffi/layout [:struct [[:x :int32]]])"
         "jolt.ffi/layout: ffi-layout aggregates using ftype are unsupported on the guile target")
(refusal "by-value procedure signature"
  "(ffi/cfn \"fixture_collision\" [[:by-value [:struct [[:x :int32]]]]] :int)"
  "jolt.ffi/foreign-fn: variadic and by-value signatures are unsupported on the guile target")
(refusal "by-value callable signature"
  "(ffi/foreign-callable identity [[:by-value [:struct [[:x :int32]]]]] :int32)"
  "jolt.ffi/foreign-callable: by-value signatures are unsupported on the guile target")
(refusal "unqualified C char width"
  "((ffi/cfn \"fixture_i8\" [:char] :int8) 42)"
  "Guile FFI type char is unsupported")
(refusal "unqualified collect-safe signature" "(ffi/foreign-callable identity [:int64] :int64 :collect-safe)"
         "jolt.ffi/foreign-callable: signature is unsupported on the guile target")

(refusal "ordinary callable string result"
  "(ffi/foreign-callable (fn [_] \"s\") [:int32] :string)"
  "jolt.ffi/foreign-callable: signature is unsupported on the guile target")

(let* ((module (current-module))
       (name '%guile-make-attached-callback)
       (native (module-ref module name)))
  (dynamic-wind
    (lambda () (module-remove! module name))
    (lambda ()
      (refusal "missing attached callback helper"
        "(ffi/foreign-callable identity [:int32] :int32 :collect-safe)"
        "jolt.ffi/foreign-callable: collect-safe helper is unavailable on the guile target"))
    (lambda () (module-define! module name native))))

(for-each
  (lambda (entry)
    (refusal (string-append "refusal " (car entry)) (cdr entry)
             (string-append "jolt.ffi/" (car entry) ": unsupported on the guile target")))
  '(("__read-into-typed!" . "(jolt.ffi/__read-into-typed! 0 :int32 (byte-array 0) 0 0)")
    ("__write-array-typed" . "(jolt.ffi/__write-array-typed 0 :int32 (byte-array 0) 0 0)")
    ("__byte-buffer" . "(jolt.ffi/__byte-buffer 0 0)")
    ("register-export" . "(ffi/register-export \"fixture_export\" 0)")
    ("__auto-guard!" . "(jolt.ffi/__auto-guard! nil)")
    ("__auto-reclaimed" . "(jolt.ffi/__auto-reclaimed)")
    ("__gc-stall-reporter!" . "(jolt.ffi/__gc-stall-reporter! nil nil)")
    ("stack-args-correct?" . "(ffi/stack-args-correct?)")
    ("load-system-library" . "(ffi/load-system-library \"c\")")
    ("system-library-candidates" . "(ffi/system-library-candidates \"c\")")
    ("load-failure-note" . "(ffi/load-failure-note [])")))

(public "alloc, sizeof, zero, typed read/write and overlap"
  "(let [p (ffi/alloc 16)]
     (try (let [zero (ffi/read p :int64)]
            (ffi/write p :int32 -123)
            (ffi/write p :int32 456 4)
            (ffi/copy p (+ p 4) 8)
            [(ffi/sizeof :pointer) zero (ffi/read p :int32 4) (ffi/read p :int32 8)])
          (finally (ffi/free p))))"
  "[8 0 -123 456]")
(public "public binary byte array transfers"
  "(let [p (ffi/alloc 4) bytes (byte-array [0 127 -128 -1])]
     (try (do (ffi/write-array p bytes) (vec (ffi/read-array p 4)))
          (finally (ffi/free p))))"
  "[0 127 -128 -1]")
(public "sliced byte transfers"
  "(let [p (ffi/alloc 4) from (byte-array [0 10 20 30]) to (byte-array 4)]
     (try (do (ffi/write-array p :byte from 1 1 2)
              (ffi/read-into! p :byte to 1 2 2)
              (vec to))
          (finally (ffi/free p))))"
  "[0 0 10 20]")
(public "public UTF-8 C string round trip"
  "(let [p (ffi/string->ptr \"é\")]
     (try (ffi/ptr->string p) (finally (ffi/free p))))"
  "\"é\"")

(refusal "late errno lookup" "(ffi/errno)"
  "jolt.ffi/errno: Guile requires :capture-native-error at the call boundary")
(define errno-call (ce "(ffi/cfn \"fixture_errno\" [:int32] :int32 {:capture-native-error true})"))
(define clobber (ce "(ffi/cfn \"fixture_errno\" [:int32] :int32)"))
(define (errno-round code)
  (let loop ((remaining 200))
    (or (zero? remaining)
        (let ((answer (errno-call code)))
          (clobber 99)
          (and (equal? (jolt-pr-readable answer) (format #f "[-1 ~a]" code))
               (loop (- remaining 1)))))))
(let ((other (call-with-new-thread (lambda () (errno-round 17)))))
  (check "boundary errno, thread A and post-capture clobber" (errno-round 18) #t)
  (check "boundary errno, thread B and post-capture clobber" (join-thread other) #t))

(define (gc-count) (assq-ref (gc-stats) 'gc-times))
(let* ((blocking (ce "(ffi/cfn \"fixture_block\" [] :int32 {:blocking true :capture-native-error true})"))
       (in-c (ce "(ffi/cfn \"fixture_in_call\" [] :int32)"))
       (data (make-vector 2048 0))
       (thread (call-with-new-thread blocking)))
  (let wait () (unless (= 1 (in-c)) (usleep 1000) (wait)))
  (let ((before (gc-count)))
    (check "C-active before allocating" (in-c) 1)
    (vector-set! data 2047 (make-bytevector 65536 42))
    (gc)
    (check "GC count advanced while bracketed by C-active flag"
           (and (> (gc-count) before) (= 1 (in-c))) #t))
  (check "live data during GC" (bytevector-u8-ref (vector-ref data 2047) 65535) 42)
  (check "blocking call captured errno" (jolt-pr-readable (join-thread thread)) "[-1 37]")
  (gc)
  (check "post-drain C-active negative control" (in-c) 0))

(public "same-thread callable"
  "(let [entry (ffi/foreign-callable (fn [x] (+ x 9)) [:int32] :int32)]
     (try ((ffi/cfn \"fixture_same_thread\" [:pointer] :int32) entry)
          (finally (ffi/free-callable entry))))"
  "26")

(define entered (make-atomic-box 0))
(define let-return (make-atomic-box #f))
(define (record-foreign-entry)
  (let loop ()
    (let ((old (atomic-box-ref entered)))
      (unless (= old (atomic-box-compare-and-swap! entered old (+ 1 old))) (loop))))
  (let wait () (unless (atomic-box-ref let-return) (usleep 1000) (wait))))

(def-var! "user" "fixture-hold" record-foreign-entry)
(let* ((address
         (ce "(let [slot (atom nil)
                     entry (ffi/foreign-callable
                             (fn [x]
                               (let [message (try (ffi/free-callable @slot)
                                                  (catch Exception e (ex-message e)))]
                                 (fixture-hold)
                                 (if (= message \"jolt.ffi/free-callable: callable is in use\")
                                   (+ x 1) -99)))
                             [:int32] :int32 :collect-safe)]
                 (reset! slot entry)
                 entry)"))
       (start (ce "(ffi/cfn \"fixture_start\" [:pointer] :int32)"))
       (run (ce "(ffi/cfn \"fixture_run\" [] :void)"))
       (detach (ce "(ffi/cfn \"fixture_detach\" [] :void)"))
       (returned (ce "(ffi/cfn \"fixture_returned\" [] :int32)"))
       (drain (ce "(ffi/cfn \"fixture_drain\" [] :void)"))
       (join (ce "(ffi/cfn \"fixture_join\" [] :int32 :blocking)"))
       (free (var-deref "jolt.ffi" "free-callable")))
  (check "two foreign pthreads acquired returned entry address" (start address) 0)
  (let ((before (gc-count)))
    (gc) (gc) (gc)
    (check "forced GC after dropping Scheme-local callable references" (> (gc-count) before) #t))
  (run)
  (let wait () (unless (= 2 (atomic-box-ref entered)) (usleep 1000) (wait)))
  (detach)
  (check "detach leaves both delayed calls in the trampoline" (returned) 0)
  (atomic-box-set! let-return #t)
  (drain)
  (check "self-free refused on both pthreads, distinct results after join" (join) 41042)
  (check "both callers returned out of the trampoline" (returned) 2)
  (check "owner frees after detach and join" (free address) jolt-nil)
  (check "callable registry no longer owns address" (hashv-ref %guile-callables address) #f))

(public "attached callback exception barrier"
  "(let [entry (ffi/foreign-callable (fn [_] (throw (ex-info \"callback failure\" {})))
                                   [:int32] :int32 :collect-safe)]
     (try ((ffi/cfn \"fixture_same_thread\" [:pointer] :int32) entry)
          (finally (ffi/free-callable entry))))"
  "0")

(define (hex->bytes text)
  (unless (even? (string-length text)) (error 'hex->bytes "odd fixture length" text))
  (let ((out (make-bytevector (quotient (string-length text) 2) 0)))
    (do ((i 0 (+ i 1))) ((= i (bytevector-length out)) out)
      (bytevector-u8-set! out i (string->number (substring text (* 2 i) (+ 2 (* 2 i))) 16)))))
(let ((provider %guile-crypto))
  (dynamic-wind
    (lambda () (set! %guile-crypto (delay #f)))
    (lambda ()
      (check "missing required OpenSSL EVP provider"
        (guard (e (#t (jolt-throwable-message (jolt-unwrap-throw e))))
          (guile-sha256 (make-bytevector 0)))
        "Guile crypto requires OpenSSL 3 libcrypto with SHA-256 and Ed25519 EVP support"))
    (lambda () (set! %guile-crypto provider))))
(let ((library (guile-crypto-library-path)))
  (check "libcrypto resolved image" (and (string? library) (string-prefix? "/" library)) #t)
  (format #t "guileffi: libcrypto path ~a~%" library))
(check "SHA-256 abc known answer"
  (guile-sha256 (r6bv:string->utf8 "abc"))
  (hex->bytes "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"))
(let* ((secret (hex->bytes "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"))
       (key (hex->bytes "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"))
       (message (make-bytevector 0))
       (signature (guile-ed25519-sign secret message)))
  (check "Ed25519 RFC 8032 public key" (guile-ed25519-public-key secret) key)
  (check "Ed25519 RFC 8032 signature" signature
    (hex->bytes (string-append
                 "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155"
                 "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")))
  (check "Ed25519 verify" (guile-ed25519-verify key message signature) #t)
  (check "Ed25519 reject changed message"
         (guile-ed25519-verify key (make-bytevector 1 1) signature) #f))
(let ((bytes (guile-yin-random-bytes 600)))
  (check "multi-chunk entropy" (bytevector-length bytes) 600)
  (check "entropy differs from an all-zero buffer" (equal? bytes (make-bytevector 600 0)) #f))
(check "portable BLAKE3 empty known answer" (guile-yin-blake3 (make-bytevector 0))
       (hex->bytes "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"))

(let* ((ports (pipe))
       (fd (fileno (car ports))))
  (display "bytes" (cdr ports))
  (force-output (cdr ports))
  (def-var! "user" "fixture-fd" fd)
  (ce "(require '[jolt.socket.native :as sock])")
  (public "socket ioctl out parameter through fixed signature"
    "(let [out (ffi/alloc 4)
           request ((ffi/cfn \"fixture_fionread\" [] :ulong))]
       (try [(first (sock/c-ioctl fixture-fd request out)) (ffi/read out :int)]
            (finally (ffi/free out))))"
    "[0 5]")
  (public "socket fcntl fd flags through fixed signature"
    "(let [getfd ((ffi/cfn \"fixture_f_getfd\" [] :int))
           setfd ((ffi/cfn \"fixture_f_setfd\" [] :int))
           flag ((ffi/cfn \"fixture_fd_cloexec\" [] :int))]
       [(first (sock/c-fcntl fixture-fd setfd flag))
        (= flag (bit-and flag (first (sock/c-fcntl fixture-fd getfd 0))))])"
    "[0 true]")
  (close-port (car ports))
  (close-port (cdr ports)))

(display "guileffi: PASS (full)\n")
