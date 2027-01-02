// Turns the symbolic hot keys of macOS on or off. SkyLight is private, so it is loaded at run time: when it or the function is
// missing, nothing happens.
#include <CoreGraphics/CoreGraphics.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include "PrivateApi.h"

typedef int32_t (*SetHotKeyFn)(int32_t hotKey, bool enabled);

typedef bool (*HotKeyIsOnFn)(int32_t hotKey);
typedef int32_t (*HotKeyValueFn)(int32_t hotKey, uint16_t *character, uint16_t *keyCode, uint32_t *modifiers);
typedef int32_t (*HotKeyModeFn)(int32_t connection, int32_t *mode);
typedef int32_t (*ConnectionFn)(void);

static SetHotKeyFn setHotKey;
static HotKeyIsOnFn hotKeyIsOn;
static HotKeyValueFn hotKeyValue;
static HotKeyModeFn hotKeyMode;
static ConnectionFn connection;

static void load(void *unused) {
    void *library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    if (library) setHotKey = (SetHotKeyFn)dlsym(library, "CGSSetSymbolicHotKeyEnabled");
    if (!setHotKey) setHotKey = (SetHotKeyFn)dlsym(RTLD_DEFAULT, "CGSSetSymbolicHotKeyEnabled");
    if (!library) return;
    hotKeyIsOn = (HotKeyIsOnFn)dlsym(library, "CGSIsSymbolicHotKeyEnabled");
    hotKeyValue = (HotKeyValueFn)dlsym(library, "CGSGetSymbolicHotKeyValue");
    hotKeyMode = (HotKeyModeFn)dlsym(library, "CGSGetGlobalHotKeyOperatingMode");
    connection = (ConnectionFn)dlsym(library, "SLSMainConnectionID");
}

// 1 is Cmd+Tab and 2 is Cmd+Shift+Tab.
void wm_set_system_cmd_tab(bool enabled) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, load);
    if (!setHotKey) return;
    setHotKey(1, enabled);
    setHotKey(2, enabled);
}

enum { kSwitchToDesktop1 = 118, kDesktopShortcuts = 16 };

// The shortcut is off by default, so it is turned on for the moment of the press. Main thread only.
bool wm_press_desktop_shortcut(int number, int64_t event_tag) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, load);
    if (number < 1 || number > kDesktopShortcuts || !setHotKey || !hotKeyIsOn || !hotKeyValue) return false;
    // An app such as a remote desktop can turn all the shortcuts off: the key would go to that app.
    int32_t mode = 0;
    if (hotKeyMode && connection && hotKeyMode(connection(), &mode) == 0 && mode != 0) return false;
    int32_t hotKey = kSwitchToDesktop1 + number - 1;
    uint16_t character = 0, keyCode = 0xFFFF;
    uint32_t modifiers = 0;
    if (hotKeyValue(hotKey, &character, &keyCode, &modifiers) != 0 || keyCode == 0xFFFF) return false;

    // How many presses still need the shortcut that wm turned on.
    static int held[kDesktopShortcuts];
    bool ours = held[number - 1] > 0 || !hotKeyIsOn(hotKey);
    if (ours) {
        if (setHotKey(hotKey, true) != 0) return false;
        held[number - 1]++;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (--held[number - 1] == 0) setHotKey(hotKey, false);
        });
    }
    for (int down = 1; down >= 0; down--) {
        CGEventRef event = CGEventCreateKeyboardEvent(NULL, keyCode, down);
        if (!event) return false;
        CGEventSetFlags(event, (CGEventFlags)modifiers);
        CGEventSetIntegerValueField(event, kCGEventSourceUserData, event_tag);
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
    }
    return true;
}
