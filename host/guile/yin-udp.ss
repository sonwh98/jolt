(define (guile-yin-udp-address host)
  (let ((ip (if (and (> (string-length host) 1)
                      (char=? (string-ref host 0) #\[)
                      (char=? (string-ref host (- (string-length host) 1)) #\]))
                 (substring host 1 (- (string-length host) 1))
                 host)))
    (catch 'system-error
      (lambda () (cons AF_INET (inet-pton AF_INET ip)))
      (lambda _ (cons AF_INET6 (inet-pton AF_INET6 ip))))))

;; TEMPORARY dht-trace diagnostics for the replication stall — one stderr
;; line per datagram sent/received/refused. Revert this whole commit once
;; the capture is read.
(define (guile-yin-dht-trace text)
  (display "dht-trace: " (current-error-port))
  (display text (current-error-port))
  (newline (current-error-port))
  (force-output (current-error-port)))

(define (guile-yin-udp-open host port limit)
  (guile-yin-file-call
    (lambda ()
      (let* ((address (guile-yin-udp-address host))
             (family (car address))
             (sock (socket family SOCK_DGRAM 0)))
        (catch #t
          (lambda ()
            (fcntl sock F_SETFD FD_CLOEXEC)
            (fcntl sock F_SETFL (logior (fcntl sock F_GETFL) O_NONBLOCK))
            (when (= family AF_INET6)
              (setsockopt sock IPPROTO_IPV6 IPV6_V6ONLY 1))
            (bind sock family (cdr address) (jnum->exact port))
            (guile-yin-dht-trace
              (format #f "udp-open bind ~a:~a -> ~a:~a limit ~a"
                      host (jnum->exact port)
                      (inet-ntop (sockaddr:fam (getsockname sock))
                                 (sockaddr:addr (getsockname sock)))
                      (sockaddr:port (getsockname sock))
                      (+ 1 (jnum->exact limit))))
            (vector sock (getsockname sock) (make-u8vector (+ 1 (jnum->exact limit)))))
          (lambda (key . args)
            (close-port sock)
            (apply throw key args)))))))

(define (guile-yin-udp-close udp)
  (guile-yin-file-call
    (lambda ()
      (guile-yin-dht-trace
        (format #f "udp-close ~a:~a" (guile-yin-udp-host udp) (guile-yin-udp-port udp)))
      (close-port (vector-ref udp 0))
      jolt-nil)))

(define (guile-yin-udp-host udp)
  (let ((address (vector-ref udp 1)))
    (inet-ntop (sockaddr:fam address) (sockaddr:addr address))))

(define (guile-yin-udp-port udp)
  (sockaddr:port (vector-ref udp 1)))

(define (guile-yin-udp-send udp host port payload)
  (guile-yin-file-call
    (lambda ()
      (let ((address (guile-yin-udp-address host)))
        (unless (= (car address) (sockaddr:fam (vector-ref udp 1)))
          (throw-jvm 'IOException "IP family mismatch"))
        (unless (= (u8vector-length payload)
                   (sendto (vector-ref udp 0) payload (car address) (cdr address)
                           (jnum->exact port)))
          (throw-jvm 'IOException "Short UDP send"))
        (guile-yin-dht-trace
          (format #f "udp-send ~a:~a -> ~a:~a len ~a"
                  (guile-yin-udp-host udp) (guile-yin-udp-port udp)
                  host (jnum->exact port) (u8vector-length payload)))
        jolt-nil))))

(define (guile-yin-udp-receive udp)
  (guile-yin-file-call
    (lambda ()
      (let ((sock (vector-ref udp 0))
            (buffer (vector-ref udp 2)))
        (catch 'system-error
          (lambda ()
            (if (pair? (car (select (list sock) '() '() 0)))
                (let* ((packet (recvfrom! sock buffer))
                       (size (car packet))
                       (sender (cdr packet)))
                  (guile-yin-dht-trace
                    (format #f "udp-recv ~a:~a <- ~a:~a len ~a~a"
                            (guile-yin-udp-host udp) (guile-yin-udp-port udp)
                            (inet-ntop (sockaddr:fam sender) (sockaddr:addr sender))
                            (sockaddr:port sender) size
                            (if (>= size (u8vector-length buffer))
                                " (buffer-full)"
                                "")))
                  (jolt-vector (inet-ntop (sockaddr:fam sender) (sockaddr:addr sender))
                          (sockaddr:port sender)
                          (if (< size (u8vector-length buffer))
                              (guile-yin-copy-bytes buffer size)
                              jolt-nil)))
                jolt-nil))
          (lambda (key . args)
            (let ((errno (system-error-errno (cons key args))))
              (if (memv errno (list EAGAIN EWOULDBLOCK EINTR))
                  (begin
                    (guile-yin-dht-trace
                      (format #f "udp-recv would-block ~a:~a errno ~a"
                              (guile-yin-udp-host udp) (guile-yin-udp-port udp)
                              errno))
                    jolt-nil)
                  (begin
                    (guile-yin-dht-trace
                      (format #f "udp-recv refused ~a:~a: ~s"
                              (guile-yin-udp-host udp) (guile-yin-udp-port udp)
                              (cons key args)))
                    (apply throw key args)
                    ) ; dht-trace temp: close refused-begin
                    ) ; close memv if
                    ) ; close errno let
                    ) ; close handler lambda
                    ) ; close catch
                    ) ; close sock/buffer let
                    ) ; close file-call lambda
                    ) ; close guile-yin-file-call
                    ) ; close define
