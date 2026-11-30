#!/bin/sh
set -eu
guile=$1
scratch=$2
cc=$3
case $(uname -s) in
  Darwin) shared=-dynamiclib; ext=dylib; install_name="-Wl,-install_name,$scratch/libremoved.dylib" ;;
  *) shared=-shared; ext=so; install_name="-Wl,-soname,libremoved.so" ;;
esac
export JOLT_GUILE_FFI_FIXTURE_A="$scratch/a.$ext"
export JOLT_GUILE_FFI_FIXTURE_B="$scratch/b.$ext"
export JOLT_GUILE_FFI_FAILED_FIXTURE="$scratch/missing-dependency.$ext"
build() {
  sh host/guile/witnesses/watchdog.sh 90 "$cc" -std=c11 -O2 -Wall -Wextra -Werror \
    -fPIC "$shared" "$@"
}
build -pthread test/guile/fixtures/ffi.c -o "$JOLT_GUILE_FFI_FIXTURE_A"
build -DFIXTURE_VALUE=22 -pthread test/guile/fixtures/ffi.c -o "$JOLT_GUILE_FFI_FIXTURE_B"
printf '%s\n' 'int fixture_dependency(void) { return 0; }' > "$scratch/dependency.c"
printf '%s\n' 'extern int fixture_dependency(void);' \
  'int fixture_needs_dependency(void) { return fixture_dependency(); }' > "$scratch/dependent.c"
build "$install_name" "$scratch/dependency.c" -o "$scratch/libremoved.$ext"
build "$scratch/dependent.c" "$scratch/libremoved.$ext" -o "$JOLT_GUILE_FFI_FAILED_FIXTURE"
mv "$scratch/libremoved.$ext" "$scratch/unavailable.$ext"
JOLT_GUILE_PROFILE=full GUILE_AUTO_COMPILE=0 \
  sh host/guile/witnesses/watchdog.sh 360 "$guile" --no-auto-compile -s test/guile/ffi-gate.ss
