(primitive-load "host/guile/yin-repl-boot.ss")
(define (guile-test-getenv name fallback)
  (or (getenv name) fallback))
(guile-yin-launch "p5b.durable"
                  (list (list (canonicalize-path "test/guile/fixtures") ".jolt")))
