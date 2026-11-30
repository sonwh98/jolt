;; Source-backed Yin session entry point, invoked from the Jolt checkout.
(primitive-load "host/guile/yin-repl-boot.ss")
(guile-yin-launch "jolt.guile.yin" '())
