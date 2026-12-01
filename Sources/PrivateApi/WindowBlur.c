// Blurs what is behind the see-through pixels of a window, by a radius. AppKit has no radius for its materials. SkyLight is
// private, so it is loaded at run time: when it or one of its functions is missing, nothing is blurred.
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include "PrivateApi.h"

typedef int32_t (*MainConnectionFn)(void);
typedef int32_t (*SetBlurFn)(int32_t connection, uint32_t window, int32_t radius);

static MainConnectionFn mainConnection;
static SetBlurFn setBlur;

static void load(void *unused) {
    void *library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    if (!library) return;
    mainConnection = (MainConnectionFn)dlsym(library, "CGSMainConnectionID");
    setBlur = (SetBlurFn)dlsym(library, "CGSSetWindowBackgroundBlurRadius");
}

void wm_set_window_blur(uint32_t window_id, int32_t radius) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, load);
    if (mainConnection && setBlur) setBlur(mainConnection(), window_id, radius);
}
