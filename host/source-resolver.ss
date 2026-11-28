;; Ordered source classpath lookup shared by embedded hosts.
(define (source-namespace-path name)
  (let ((chars (string->list name)))
    (let check ((rest chars) (need-name? #t))
      (unless (cond
                ((null? rest) (not need-name?))
                ((char=? (car rest) #\.) (and (not need-name?) (check (cdr rest) #t)))
                ((or (char-alphabetic? (car rest)) (char-numeric? (car rest))
                     (memv (car rest) '(#\- #\_)))
                 (check (cdr rest) #f))
                (else #f))
        (throw-jvm 'IllegalArgumentException (string-append "Invalid namespace: " name))))
    (list->string
      (map (lambda (ch) (case ch ((#\.) #\/) ((#\-) #\_) (else ch))) chars))))

(define (source-find-file roots name regular-file?)
  (let ((base (source-namespace-path name)))
    (let find-root ((rest roots))
      (and (pair? rest)
           (let find-suffix ((suffixes (cdar rest)))
             (if (null? suffixes)
                 (find-root (cdr rest))
                 (let ((file (string-append (caar rest) "/" base (car suffixes))))
                   (if (regular-file? file)
                       file
                       (find-suffix (cdr suffixes))))))))))

(define (source-yin-roots join overlay repo app)
  (list (list (join overlay repo) ".jolt")
        (list (join "src/jolt" app) ".jolt" ".cljc" ".clj")
        (list (join "src/cljc" app) ".cljc" ".clj")
        (list (join "src/clj" app) ".clj")
        (list (join "stdlib" repo) ".jolt" ".cljc" ".clj")
        (list (join "jolt-core" repo) ".cljc" ".clj")))
