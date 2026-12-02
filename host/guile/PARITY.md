# Yin REPL backend parity

Phase 6 fork audit at the `guile/stores` handoff, `45fe5194`. The table cites the
scope exercised by each test. **Refused** identifies an asserted diagnostic,
**documented** identifies a declared host boundary whose exact refusal needs
gate evidence. **Evidence pending** identifies other coverage still needed. The timing cells describe their individual probes and cache
conditions.

| Capability | `jvm` | `node` | `dart` | `jolt-chez` | `jolt-gambit` | `jolt-guile` |
| --- | --- | --- | --- | --- | --- | --- |
| `mem` store and local evaluation | JVM · `yin.repl.store-test`, `yin.repl.main-test` | Node · `yin.repl.store-test`, `yin.repl.main-test` | Dart · `yin.repl.store-test`, `yin.repl.main-test` | `bb test:jolt-shell` · `src/dev/jolt_shell_session.clj` | [Session](#gambit-gates) | [Session](#guile-runs) · ordered replies, reset and EOF |
| `file:<dir>` durability | JVM · `yin.repl.store-test`, `dao.space.store.fs-test`, `yin.repl.state-test` | Node · `yin.repl.store-test`, `dao.space.store.fs-test`, `yin.repl.state-test` | Dart · `yin.repl.store-test`, `dao.space.store.fs-test`, `yin.repl.state-test` | `bb probe:jolt-file` · `native/jolt-file/probes/run.clj` | [Durable](#gambit-gates) · reopen, exclusive create, rival/alias lock and state resume | [Durable](#guile-runs) · byte/HEAD recovery, state resume, alias/rival lock and failure before HEAD publication |
| `dht:<dir>` store | JVM · `yin.repl.dht-test`, `yin.repl.state-test` | Node · `yin.repl.dht-test`, `yin.repl.state-test` | Dart · `yin.repl.dht-test`, `yin.repl.state-test` | `bb test:jolt-shell` and `bb probe:jolt-file` for session and storage substrate. Composed-store coverage is partial · `test/resources/yin/repl/jolt-applicability.edn`. The J3 `:dht-refusal` fixture predates the J7 store work | [Durable](#gambit-gates) · bytes and HEAD after process restart | [Durable](#guile-runs) · source HEAD and matching peer bytes after independent restarts |
| UDP DHT replication | JVM slow · `yin.repl.dht-process-test` · separate processes | Node · `yin.repl.dht-test`, `dao.jing.dht.kad-test` · composed/portable coverage. JVM slow · `yin.repl.dht-process-test` · Node peer | Dart · `yin.vm.linker.dht-end-to-end-test`, `dao.jing.dht.kad-test` · portable coverage | `bb probe:jolt-udp`, `bb probe:jolt-udp-failures` · UDP substrate. Full peer coverage pending · `test/resources/yin/repl/jolt-applicability.edn` | [DHT and durable](#gambit-gates) · UDP loopback and replicated bytes | [DHT and durable](#guile-runs) · idle UDP exchange and durable two-peer replication |
| Signed DHT names | JVM · `yin.repl.dht-test`, `yin.repl.dht-head-test` | Node · `yin.repl.dht-test`, `yin.repl.dht-head-test` | Dart · `yin.repl.dht-test`, `yin.repl.dht-head-test` | `bb probe:jolt-crypto` · crypto substrate. Publication coverage is partial · `test/resources/yin/repl/jolt-applicability.edn` | Documented unavailable · [Gambit FFI and Yin limits](../gambit/ffi/README.md) | [DHT and durable](#guile-runs) · Ed25519 known answers and publisher identity. [FFI](#guile-runs) asserts tamper rejection |
| WebSocket head board and join token | JVM slow · `yin.repl.dht-head-test`, `yin.repl.dht-process-test` | Node · `yin.repl.dht-head-test` · lifecycle coverage | Dart · `yin.repl.dht-head-test` · lifecycle coverage | `bb probe:jolt-ws` · WebSocket substrate. DHT follow coverage pending · `test/resources/yin/repl/jolt-applicability.edn` | Documented unavailable · [Gambit FFI and Yin limits](../gambit/ffi/README.md) | **Refused** · “no head board, no token” in [Durable](#guile-runs) |
| Clojure frontend | JVM · `yin.repl.main-test` | Node · `yin.repl.main-test` | Dart · `yin.repl.main-test` | `bb test:jolt-shell` · `test/resources/yin/repl/transcripts/local.edn` | [Session](#gambit-gates) · evaluation and state | [Session](#guile-runs) · evaluation and state |
| Python source frontend | JVM · `yin.repl.frontend-catalog-test`, `yin.repl.python-antlr-test` | Node · `yin.repl.frontend-catalog-test`, `yin.repl.python-antlr-test` | Dart · `yin.repl.frontend-catalog-test`, `yin.repl.python-antlr-test` | `bb test:jolt-j5`, `bb probe:jolt-j5` · native helper when provisioned, missing helper yields `unavailable-parser` | **Refused** · `unavailable-parser` in [Session](#gambit-gates) | **Refused** · `unavailable-parser` in [Session](#guile-runs) |
| PHP source frontends | JVM · `yin.repl.php-parser-test` | Java parser manifests · `antlr/php/manifest.edn`. Live selection evidence pending · `yin.repl.frontend-catalog-test` | Java parser manifests · `antlr/php/manifest.edn`. Live selection evidence pending · `yin.repl.frontend-catalog-test` | `bb test:jolt-shell` · PHP selection and evaluation in `:vm-corpus` (`test/resources/yin/repl/transcripts/local.edn`) | Evidence pending · [Session](#gambit-gates) asserts the Python refusal | Evidence pending · [Session](#guile-runs) asserts the Python refusal |
| TypeScript source frontends | JVM slow · `yang.typescript.antlr.e2e-test` · JVM parser and lowering coverage | Java parser manifests · `antlr/typescript/manifest.edn`. Live selection evidence pending · `yin.repl.frontend-catalog-test` | Java parser manifests · `antlr/typescript/manifest.edn`. Live selection evidence pending · `yin.repl.frontend-catalog-test` | Evidence pending · `src/dev/jolt_shell_session.clj` and `test/resources/yin/repl/jolt-applicability.edn` | Evidence pending · [Session](#gambit-gates) asserts the Python refusal | Evidence pending · [Session](#guile-runs) asserts the Python refusal |
| FFI qualified set | JVM · `yin.vm.ffi-test`, `yin.vm.semantic-ffi-test` · Yin host bridge | Node · `yin.vm.ffi-test`, `yin.vm.semantic-ffi-test` · Yin host bridge | Dart · `yin.vm.ffi-test`, `yin.vm.semantic-ffi-test` · Yin host bridge | `make ffi` · [Chez FFI tests](../../test/chez) · native ABI, memory, callbacks and loader | [FFI](#gambit-gates) · finite ABI registry, memory, scalar calls, declared vararg tails and errno pairs | [FFI](#guile-runs) · scoped loading, scalar/pointer calls, memory, errno pairs, blocking/GC and qualified callbacks. [Session](#guile-runs) exercises the REPL path |
| FFI refusals | JVM · `yin.vm.ffi-test` · bridge errors | Node · `yin.vm.ffi-test` · bridge errors | Dart · `yin.vm.ffi-test` · bridge errors | [Foreign-thread gate](../../test/chez/ffi-foreign-thread-test.sh) · unsupported collect-safe callback signatures | **Refused** · unqualified blocking, aggregates/layout, callables, bare varargs and other unregistered shapes in [FFI](#gambit-gates) | **Refused** · variadic/by-value signatures, ftype layout, unqualified callback signatures, unsupported C `char` and enumerated operations in [FFI](#guile-runs) |
| WebSocket shell serving | JVM · `yin.repl.serve-test`, `yin.repl.serve-connect-wire-test` | Node · `yin.repl.serve-test`, `yin.repl.host.node-test` | Dart · `yin.repl.serve-test`, `dao.stream.ws.dart-test` · serving seam and socket adapter. JVM wire suite · `yin.repl.main-test/a-dart-client-attaches-to-this-jvm-server` covers the client side | `bb probe:jolt-ws` · `src/dev/jolt_ws_probe.clj`, headless serving and wire behavior | Documented unavailable · [host adapter](../gambit/yin/yin/repl/host.jolt). Exact serving refusal evidence pending | [Host adapter](yin/yin/repl/host.jolt) refuses bind/connect. [Durable](#guile-runs) asserts no listener for the head board |
| Startup time to first prompt | `bb test:jolt-shell` · `src/dev/jolt_shell_session.clj` records `first-prompt-ms` | Evidence pending · `yin.repl.main-test` covers startup behavior | Evidence pending · `yin.repl.main-test` covers startup behavior | `bb test:jolt-shell` · `src/dev/jolt_shell_session.clj` records `first-prompt-ms` | 55.131 s with compiled boot in the existing session run · `jolt-ffi-p2final/build/yinrepl2.log` · [prompt timer](../../test/gambit/yin-prompt-time.py) | Exact first-prompt time pending · [Session](#guile-runs) asserts prompt arrival. The Darwin durable restart reached the prompt and exited within 28 min 28 s of child identity, based on the `source-restart.{stderr,stdout}` modification times in `build/guile/guiledht-durable/run.WlQvya/` (whole-session bound after identity) |
| Source/compiled Yin reply equivalence | Inapplicable · JVM entry in `src/dev/yin_repl_launch.clj` | Inapplicable · Node entry in `src/dev/yin_repl_launch.clj` | Inapplicable · Dart entry in `src/dev/yin_repl_launch.clj` | Inapplicable to the two-mode Yin gate · Chez entry in `src/dev/yin_repl_launch.clj` | [Equivalence](#gambit-gates) · independent sessions and byte comparison | Inapplicable · [source-only entry](yin-repl-main.ss), per [design](DESIGN.md#gates-and-ci) |

For Datomworld, JVM, Node and Dart mean `bb test:clj`, `bb test:cljs` and
`bb test:cljd` respectively. JVM slow means `bb test:all:clj`. Dot-separated
names identify test namespaces and `src/`, `test/resources/`, `native/`
and `antlr/` paths in those cells resolve from the paired Datomworld root.
Yin host bridge tests exercise the runtime's dispatch protocol. The native
Jolt FFI gates exercise the public `jolt.ffi` ABI for their Scheme host.

## Gambit gates

- **Session:** `make gambityinrepl` · [ordered terminal transcript](../../test/gambit/yin-repl-session.sh).
- **DHT:** `make gambitdht` · [loopback and request-ring probe](../../test/gambit/yin-dht-probe.sh).
- **Durable:** `make gambitdht-durable` · [multi-process durability probe](../../test/gambit/yin-dht-durable.py).
- **FFI:** `make gambitffi` · [public compiler path](../gambit/ffi/gambitffi-public.ss)
  and [qualification and refusal details](../gambit/ffi/README.md).
- **Equivalence:** `make gambityinequivalence` · [source/compiled comparator](../../test/gambit/yin-equivalence.py).

## Guile runs

- **Session:** `guileyinrepl` · `yinrepl.log` and [transcript assertions](../../test/guile/yin-repl-session.sh).
- **DHT:** `guiledht` · `guiledht.log`, [peer harness](../../test/guile/yin-dht.py)
  and [crypto and storage probe](../../test/guile/yin-dht-main.ss).
- **Durable:** `guiledht-durable` · `durable.log` and [multi-process harness](../../test/guile/yin-dht.py).
- **FFI:** `guileffi` · `jolt-guile-ffi/build/guile/guileffi/run.XIFEQl/gate.log`
  and [public ABI and refusal assertions](../../test/guile/ffi-gate.ss).
  The audit has [recorded witnesses](witnesses/results/README.md) for
  [loading/errno](witnesses/results/w4-errno.out), [blocking/GC](witnesses/results/w5-blocking-gc.out),
  [foreign threads](witnesses/results/w7-fthread.out), [files](witnesses/results/w8-files.out),
  [networking](witnesses/results/w9-net.out) and [crypto](witnesses/results/w11-crypto.out).
  These isolate host primitives. The gates exercise the Jolt and Yin paths.

Darwin arm64 artifacts are under
`jolt-guile-stores/build/guile-5b/logs-verify/` relative to the workspace
parent. The three gates returned zero at `97c834e9` in `summary.txt`.
The serial evidence at `45fe5194` is in
`jolt-guile-stores/build/guile-5b/logs-r4/` for the DHT and durable gates.
See the [Phase 4 baseline](PHASE4-BASELINE.md) for the earlier source session.

Linux x86-64 evidence is orchestrator-verified on jupiter with Guile 3.0.11
at `45fe5194`, paired with Datomworld `~/ci/dw-repl-dw-gate` at
`bb9997ec` or later. The Phase 6 addendum points to
`~/ci/logs/jolt-5b-linux-r4-*/` with `guiledht-rc=0`, `durable-rc=0` and
`yinrepl-rc=0` (`ALL-DONE`). The r4 logs identify their own `run.*`
directories. The earlier `build/guile/guiledht-durable/run.JUrdup` is r3.

The tested refusals above supply the fork evidence for the Datomworld
known-gaps relay. Coverage marked pending still needs a gate or receipt
before it can be classified. The Phase 6 exact-pin qualification belongs
to the orchestrator.
