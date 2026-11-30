# Guile public FFI

The Guile 3.0.11 adapter uses Guile's fixed-signature libffi calls. Native
libraries are retained by handle. Use `find-symbol` with the library returned
by `load-library` and call the address with `pointer-fn` to select a definition
when libraries export the same name. By-name calls prefer registered libraries
in registration order, then the platform helper and the process namespace.
A capture-native-error call returns `[result errno]` using the errno value
Guile captures at the native boundary. The blocking and ordinary constructors
use the same Guile call path.

Scalar storage uses native byte order and widths. Pointers are exact integer
addresses. The caller owns the lifetime and extent of foreign memory.
`copy` and byte-array moves permit overlap. The socket POSIX ioctl and fcntl
bindings pass through fixed-signature wrappers for `FIONBIO`, `FIONREAD`,
`F_GETFD`, `F_SETFD`, `F_GETFL`, and `F_SETFL`. The C wrappers include the
platform headers and pass the variadic tail using the native ABI.

## Callback ownership

An ordinary callable can run on a thread already in Guile mode.
The attached callable currently admits `[:int32] :int32` and returns zero
if the Scheme function throws or cannot supply an int32 result. Its C libffi
closure enters Scheme via `scm_with_guile`. The callable registry keeps the
trampoline and its owners alive even when Scheme retains only the entry
address.

Before `free-callable`, the native owner detaches the callback from the
producer, then joins or otherwise synchronizes with every caller that might
already hold its address. Synchronization must cover return out of the
trampoline, since a callback body can finish while the caller still executes
trampoline instructions. The owner does the wait outside the registry mutex.
After the drain, `free-callable` removes the registry root and synchronously
releases the native attached closure and CIF. A callback that tries to free
itself raises `jolt.ffi/free-callable: callable is in use` and can catch that
error. The registration remains available for the owner to release later.

## Capability gaps

| Surface | Message or gate |
| --- | --- |
| Variadic and by-value procedures | `jolt.ffi/foreign-fn: variadic and by-value signatures are unsupported on the guile target` |
| Late errno lookup | `jolt.ffi/errno: Guile requires :capture-native-error at the call boundary` |
| Layouts | `jolt.ffi/layout: ffi-layout aggregates using ftype are unsupported on the guile target` |
| By-value callables | `jolt.ffi/foreign-callable: by-value signatures are unsupported on the guile target` |
| C char | `Guile FFI type char is unsupported` |
| Other attached signatures and ordinary string-returning callables | `jolt.ffi/foreign-callable: signature is unsupported on the guile target` |
| Attached helper unavailable | `jolt.ffi/foreign-callable: collect-safe helper is unavailable on the guile target` |
| Typed bulk arrays, direct byte buffers, AOT export, automatic arenas, GC stall reporter, Chez stack probe, and generic system-library discovery helpers | Each unsupported operation names itself, followed by `: unsupported on the guile target`. See the `guileffi` refusal rows. |
| SHA-256 and Ed25519 provider missing | `Guile crypto requires OpenSSL 3 libcrypto with SHA-256 and Ed25519 EVP support` |
| File-backed and DHT stores | Phase 5b. The Yin session reports `Only the mem index store is available on the guile target` for a file store. |

SHA-256 and Ed25519 use a single OpenSSL EVP library handle. Linux tries
`libcrypto.so.3` first. Darwin tries the OpenSSL 3 Homebrew installation before
probing the bare name in a watchdogged child, then opens only an eligible
absolute path in the parent. Entropy comes from OS `getentropy` in chunks of
at most 256 bytes. BLAKE3 uses the existing vendored portable implementation.

Run `make guileffi` with the pinned Guile, its headers, libffi, pkg-config,
and the native compiler. The gate prints its evidence directory and records
bounded ABI, public Jolt, callback, and crypto checks there.
