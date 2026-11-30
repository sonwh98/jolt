#include <ffi.h>
#include <libguile.h>
#include <stdint.h>
#include <stdlib.h>

struct callback {
    ffi_cif cif;
    ffi_type *args[1];
    ffi_closure *closure;
    void *entry;
    SCM procedure;
};

struct invocation {
    struct callback *callback;
    int32_t argument;
    int32_t result;
};

static SCM
invoke(void *data)
{
    struct invocation *call = data;
    SCM answer = scm_call_1(call->callback->procedure, scm_from_int32(call->argument));
    call->result = scm_to_int32(answer);
    return SCM_UNSPECIFIED;
}

static SCM
callback_error(void *data, SCM key, SCM args)
{
    (void)data;
    (void)key;
    (void)args;
    return SCM_UNSPECIFIED;
}

static void *
invoke_in_guile(void *data)
{
    scm_c_catch(SCM_BOOL_T, invoke, data, callback_error, data, NULL, NULL);
    return NULL;
}

static void
trampoline(ffi_cif *cif, void *result, void **args, void *data)
{
    (void)cif;
    /* Zero is the failure result for the admitted int32 -> int32 signature. */
    struct invocation call = {data, *(int32_t *)args[0], 0};
    scm_with_guile(invoke_in_guile, &call);
    *(ffi_sarg *)result = call.result;
}

static SCM
make_callback(SCM procedure)
{
    struct callback *cb = calloc(1, sizeof *cb);
    if (cb != NULL) {
        cb->args[0] = &ffi_type_sint32;
        if (ffi_prep_cif(&cb->cif, FFI_DEFAULT_ABI, 1, &ffi_type_sint32, cb->args) == FFI_OK) {
            cb->closure = ffi_closure_alloc(sizeof *cb->closure, &cb->entry);
            if (cb->closure != NULL &&
                ffi_prep_closure_loc(cb->closure, &cb->cif, trampoline, cb, cb->entry) == FFI_OK) {
                cb->procedure = scm_gc_protect_object(procedure);
                return scm_cons(scm_from_pointer(cb->entry, NULL), scm_from_pointer(cb, NULL));
            }
        }
        if (cb->closure != NULL)
            ffi_closure_free(cb->closure);
        free(cb);
    }
    scm_misc_error("jolt.ffi/foreign-callable", "Guile libffi closure allocation failed", SCM_EOL);
    return SCM_UNSPECIFIED;
}

static SCM
free_callback(SCM handle)
{
    /* The owner has detached and joined through return out of the trampoline. */
    struct callback *cb = scm_to_pointer(handle);
    ffi_closure_free(cb->closure);
    scm_gc_unprotect_object(cb->procedure);
    free(cb);
    return SCM_UNSPECIFIED;
}

void
jolt_guile_init_callbacks(void)
{
    scm_c_define_gsubr("%guile-make-attached-callback", 1, 0, 0, make_callback);
    scm_c_define_gsubr("%guile-free-attached-callback", 1, 0, 0, free_callback);
}
