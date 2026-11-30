# Guile Yin Phase 4 baseline

The Phase 4 source launcher reports `jolt-target: guile` and completes the
ordered transcript and independent EOF session on Darwin arm64 and Linux
x86-64. The Linux run used the unmodified Jolt revision
`86911e22e1744c4ba650c9582257a6a9f2207159` and the Datomworld launcher and
sources from `20dbfe76`.

| Platform | Transcript and EOF evidence |
| --- | --- |
| Darwin arm64 · darkstar | `/Users/sto/workspace/jolt-guile-repl/build/guile/guileyinrepl/run.kwqNmV/{transcript,eof}.log` |
| Linux x86-64 · jupiter | `/home/sto/ci/jolt-guile-5a.WV6qTH/jolt/build/guile/guileyinrepl/run.S3krXo/{transcript,eof}.log` |
| Linux gate verdict | `/home/sto/ci/jolt-guile-5a.WV6qTH/phase4-provisioned.log` |

The Linux run used jupiter because shiva's SSH host key could not be
verified from darkstar. The scratch clone initialized Jolt's pinned submodules.
Guile 3.0.11 was built with `ci/build-guile.sh` in the scratch directory,
with local libffi and pkg-config build dependencies. The launcher used its
normal `build/tools/jolt-env.sh` with explicit paths to the provisioned
tools. Its automatic bootstrap had stopped at the system package check,
which did not see the scratch-local dependencies. The launcher performed its
own child identity check in both sessions.

```sh
JOLT_REQUIRE_GUILE=1 timeout 7300 make guileyinrepl \
  CHEZ="$chez" JOLT_CHEZ="$chez" GAMBIT_PREFIX="$gambit" \
  GUILE_PREFIX="$guile" DATOMWORLD_ROOT="$datomworld"
```

Both transcripts show evaluation, local state, divide-by-zero and unavailable
Python parser errors, the four-byte `:int32` size, the reset-first store
refusal, continued evaluation, reset, and clean quit. The separate EOF
sessions show the Guile identity and `Bye`.
