#!/bin/sh
set -eu
root=$1
scratch=$2
repo=$PWD
case "$scratch" in
  /*) ;;
  *) scratch=$repo/$scratch ;;
esac
export JOLT_GUILE_FORK="$repo"
export GUILE_LOAD_COMPILED_PATH=
cd "$root"
run_session() {
  XDG_CACHE_HOME="$scratch/$1-cache" python3 -c '
import os
import signal
import subprocess
import sys

with subprocess.Popen(sys.argv[1:], start_new_session=True) as child:
    try:
        sys.exit(child.wait(timeout=7200))
    except subprocess.TimeoutExpired:
        os.killpg(child.pid, signal.SIGKILL)
        sys.exit("guileyinrepl: TIMEOUT after 7200s")
' bb yin-repl --backend jolt-guile --no-state --index-store mem
}
for session in transcript eof; do mkdir -p "$scratch/$session-cache"; done

if run_session transcript >"$scratch/transcript.log" 2>&1 <<'FORMS'
(+ 1 2)
((fn [x] (* x x)) 7)
(def p4-score 100)
(+ p4-score 1)
(/ 1 0)
(lang :yang/python)
(require 'jolt.ffi)
(jolt.ffi/sizeof :int32)
(jolt.ffi/alignof :pointer)
(jolt.ffi/sizeof :char)
(jolt.ffi/stack-args-correct?)
(use-store "file:phase-4-unused")
(+ p4-score 1)
(reset)
(use-store "file:phase-5a-unused")
(+ 40 2)
(quit)
FORMS
then
  cat "$scratch/transcript.log"
else
  cat "$scratch/transcript.log" >&2
  exit 1
fi

awk '
  /^jolt-target: guile$/ { identities++; next }
  /^jolt-target: / { unexpected = 1 }
  /^yin> 3$/ && step == 0 { step++; next }
  /^yin> 49$/ && step == 1 { step++; next }
  /^yin> 100$/ && step == 2 { step++; next }
  /^yin> 101$/ && step == 3 { step++; next }
  /^yin> Error: .*[Dd]ivid(e|ed) by zero/ && step == 4 { step++; next }
  /^yin> Error: unavailable-parser: Yin REPL language :yang\/python/ && step == 5 { step++; next }
  /^yin> \047jolt[.]ffi$/ && step == 6 { step++; next }
  /^yin> 4$/ && step == 7 { step++; next }
  /^yin> 8$/ && step == 8 { step++; next }
  /^yin> Error: Guile FFI type char is unsupported$/ && step == 9 { step++; next }
  /^yin> Error: jolt[.]ffi\/stack-args-correct[?]: unsupported on the guile target$/ && step == 10 { step++; next }
  /^yin> Error: cannot switch index store while the session holds evaluated state; run [(]reset[)] first$/ && step == 11 { step++; next }
  /^yin> 101$/ && step == 12 { step++; next }
  /^yin> SemanticVM reset$/ && step == 13 { step++; next }
  /^yin> Error: Only the mem index store is available on the guile target$/ && step == 14 { step++; next }
  /^yin> 42$/ && step == 15 { step++; next }
  /^yin> Bye$/ && step == 16 { step++; next }
  /^yin>/ { unexpected = 1 }
  END { exit !(identities == 1 && step == 17 && !unexpected) }
' "$scratch/transcript.log"

if run_session eof </dev/null >"$scratch/eof.log" 2>&1; then
  cat "$scratch/eof.log"
else
  cat "$scratch/eof.log" >&2
  exit 1
fi
awk '
  /^jolt-target: guile$/ { identities++; next }
  /^jolt-target: / { unexpected = 1 }
  /^yin> Bye$/ { replies++; next }
  /^yin>/ { unexpected = 1 }
  END { exit !(identities == 1 && replies == 1 && !unexpected) }
' "$scratch/eof.log"
echo 'guileyinrepl: PASS (full)'
