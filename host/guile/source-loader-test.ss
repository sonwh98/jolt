(primitive-load "host/guile/boot.ss")
(load "host/guile/source-loader.ss")
(load "host/guile/yin-repl-driver.ss")

(define (source-check label expected thunk)
  (let ((actual (guard (e (#t (jolt-throwable-message (jolt-unwrap-throw e))))
                  (thunk))))
    (unless (equal? expected actual)
      (error 'guilesourceload label 'expected expected 'actual actual))
    (format #t "guilesourceload: ~a = ~s\n" label actual)))

(define (ce source)
  (jolt-pr-readable (jolt-eval-string source)))

(guile-install-source-loader!
  '(("test/guile/fixtures/source-load" ".jolt" ".cljc")
    ("host/yin" ".jolt")
    ("stdlib" ".jolt" ".cljc" ".clj"))
  '("clojure.core"))
(source-check "booted namespace" "nil" (lambda () (ce "(require 'clojure.core)")))
(source-check "suffix order, dependencies and reader feature" "42"
  (lambda () (ce "(require '[p4.entry :as entry]) entry/answer")))
(source-check "reload" "require option is unsupported on the guile source loader: :reload"
  (lambda () (ce "(require 'p4.entry :reload)")))
(source-check "alias-only lookup" "No source for namespace: p4.absent"
  (lambda () (ce "(require '[p4.absent :as-alias absent]) (require 'p4.absent)")))
(source-check "failed load" "fixture failed"
  (lambda () (ce "(require 'p4.broken)")))
(source-check "caller namespace after failure" "user" chez-current-ns)
(source-check "source binding after failure" "nil" (lambda () (ce "*file*")))
(source-check "failed load retry" "Earlier namespace load failed: p4.broken"
  (lambda () (ce "(require 'p4.broken)")))
(source-check "cycle" "Cyclic namespace load: p4.cycle-a"
  (lambda () (ce "(require 'p4.cycle-a)")))
(let ((other (make-module)))
  (source-check "raw Scheme targets captured module" #t
    (lambda ()
      (save-module-excursion
        (lambda ()
          (set-current-module other)
          (eq? (guile-source-scheme-eval "(define source-probe 42) (interaction-environment)")
               (jolt-boot-module))))))
  (source-check "raw definition lives in captured module" 42
    (lambda () (module-ref (jolt-boot-module) 'source-probe))))
(source-check "public FFI source loads" "4"
  (lambda () (ce "(require 'jolt.ffi) (jolt.ffi/sizeof :int32)")))
;; The reference pattern and digests are also exercised by Gambit's gate.
(for-each
  (lambda (row)
    (let* ((size (car row))
           (input (make-u8vector size 0)))
      (do ((i 0 (+ i 1))) ((= i size))
        (bytevector-u8-set! input i (modulo i 251)))
      (source-check (format #f "BLAKE3 (~a bytes)" size) (cdr row)
        (lambda ()
          (let ((digest (guile-yin-blake3 input)))
            (unless (u8vector? digest) (error "Digest must be a Jolt byte array"))
            (call-with-output-string
              (lambda (port)
                (do ((i 0 (+ i 1))) ((= i 32))
                  (format port "~2,'0x" (bytevector-u8-ref digest i))))))))))
  '((0 . "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
    (64 . "4eed7141ea4a5cd4b788606bd23f46e212af9cacebacdc7d1f4c6dc7f2511b98")
    (16384 . "f875d6646de28985646f34ee13be9a576fd515f76b5b0a26bb324735041ddde4")))
(source-check "multi-chunk entropy output length" 600
  (lambda ()
    (let ((bytes (guile-yin-random-bytes 600)))
      (and (u8vector? bytes) (bytevector-length bytes)))))
(source-check "session UUID uses version 4 and the RFC variant" "true"
  (lambda ()
    (ce "(boolean (re-matches #\"[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\" (str (random-uuid))))")))
(source-check "terminal output is unquoted" "yin> \n"
  (lambda () (jolt-eval-string "(with-out-str (println \"yin> \"))")))
(source-check "Yin renders quoted module names without a Java writer" "'jolt.ffi"
  (lambda ()
    (jolt-eval-string "(require 'dao.pretty) (dao.pretty/pp-str '(quote jolt.ffi))")))
(source-check "object arraycopy preserves overlapping ranges" "[1 2 3 3 5]"
  (lambda ()
    (ce "(let [a (object-array [1 2 3 4 5])]
           (System/arraycopy a 0 a 1 3)
           (System/arraycopy a 1 a 0 3)
           (vec a))")))
(let ((wake (with-input-from-string "one line\n" guile-yin-wake))
      (lines '()))
  (dynamic-wind
    (lambda () #f)
    (lambda ()
      (let ((on-line (lambda (line) (set! lines (cons line lines)))))
        (guile-yin-wait-input! wake 1000 on-line)
        (guile-yin-wait-input! wake 1000 on-line)
        (source-check "owner receives line and EOF in order" (list jolt-nil "one line")
          (lambda () lines))))
    (lambda () (guile-yin-close-wake! wake))))
(display "guilesourceload: PASS (full)\n")
