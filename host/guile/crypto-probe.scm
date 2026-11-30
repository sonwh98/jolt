;; Isolate a Darwin bare-name lookup because the system stub can abort in dlopen.
(use-modules (system foreign) (system foreign-library))

(let* ((handle (load-foreign-library "libcrypto"))
       (symbol (foreign-library-pointer handle "EVP_sha256"))
       (dladdr (foreign-library-function #f "dladdr" #:return-type int #:arg-types '(* *)))
       (types '(* * * *))
       (info (make-c-struct types (make-list 4 %null-pointer))))
  (when (zero? (dladdr symbol info)) (exit 1))
  (let ((path (pointer->string (car (parse-c-struct info types)))))
    (unless (and (string-prefix? "/" path) (not (string-prefix? "/usr/lib/" path)))
      (exit 1))
    (display path)
    (newline)))
