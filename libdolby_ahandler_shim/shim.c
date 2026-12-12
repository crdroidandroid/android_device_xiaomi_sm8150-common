// libdolby_ahandler_shim: lets the Dolby DMS (libdlbdsservice) run on the
// Android 14+ libstagefright_foundation instead of the v33 copy.
//
// Dolby's EventHandler (an AHandler subclass) was compiled with the old AHandler
// layout: uint32 mMessageCounter at 0x2c, KeyedVector at 0x30, its own fields
// from 0x58, object size 0x70. Android 14 widened mMessageCounter and appended
// Mutex mLock (0x60) plus delivery-status fields (up to 0x98). The new
// AHandler::deliverMessage therefore locks Dolby's pointers as a mutex (hang)
// and writes past the 0x70 object (heap corruption).
//
// The foundation library calls deliverMessage / getDeliveryStatus through its
// PLT, so this shim (loaded before it: first-level NEEDED of the DMS executable,
// or LD_PRELOAD) takes them over. For Dolby's EventHandler only, it skips the
// new bookkeeping and calls onMessageReceived directly; every other handler goes
// to the real functions. ALooperRoster::setID and AMessage's id()/getLooper()
// use offsets 0x10/0x18, which did not change.
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>

#define SYM_DELIVER "_ZN7android8AHandler14deliverMessageERKNS_2spINS_8AMessageEEE"
#define SYM_STATUS  "_ZN7android8AHandler17getDeliveryStatusERbRjRl"
#define SYM_VTABLE  "_ZTVN7android19DolbyManagerService12EventHandlerE"
#define SYM_ONMSG   "_ZN7android19DolbyManagerService12EventHandler17onMessageReceivedERKNS_2spINS_8AMessageEEE"

typedef void (*deliver_fn)(void *self, const void *msg);
typedef void (*status_fn)(void *self, bool *d, uint32_t *w, int64_t *us);

// dolby_onmsg is written before dolby_vptr is published (release) and only
// read after it is seen (acquire); racing first calls store the same values.
static deliver_fn real_deliver, dolby_onmsg;
static status_fn real_status;
static void *dolby_vptr;

__attribute__((constructor)) static void init(void) {
    real_deliver = (deliver_fn)dlsym(RTLD_NEXT, SYM_DELIVER);
    real_status = (status_fn)dlsym(RTLD_NEXT, SYM_STATUS);
}

// libdlbdsservice may load after us, so resolve Dolby's symbols on first use.
static bool is_dolby(void *self) {
    void *vp = __atomic_load_n(&dolby_vptr, __ATOMIC_ACQUIRE);
    if (!vp) {
        char *vt = dlsym(RTLD_DEFAULT, SYM_VTABLE);
        deliver_fn on = (deliver_fn)dlsym(RTLD_DEFAULT, SYM_ONMSG);
        if (!vt || !on) return false;
        dolby_onmsg = on;
        vp = vt + 16;  // vptr points past offset-to-top and typeinfo
        __atomic_store_n(&dolby_vptr, vp, __ATOMIC_RELEASE);
    }
    return *(void **)self == vp;
}

__attribute__((visibility("default")))
void _ZN7android8AHandler14deliverMessageERKNS_2spINS_8AMessageEEE(void *self, const void *msg) {
    if (is_dolby(self)) { dolby_onmsg(self, msg); return; }
    if (real_deliver) real_deliver(self, msg);
}

__attribute__((visibility("default")))
void _ZN7android8AHandler17getDeliveryStatusERbRjRl(void *self, bool *d, uint32_t *w, int64_t *us) {
    if (is_dolby(self)) { *d = false; *w = 0; *us = 0; return; }
    if (real_status) {
        real_status(self, d, w, us);
    } else {
        *d = false; *w = 0; *us = 0;
    }
}
