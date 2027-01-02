#ifndef WM_PRIVATE_API_H
#define WM_PRIVATE_API_H

#include <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>
#include <stdint.h>

AXError _AXUIElementGetWindow(AXUIElementRef element, uint32_t *identifier);
/// The element with the id in the token (pid, 0, "coco", id). It works for a window on a desktop that does not show.
AXUIElementRef _AXUIElementCreateWithRemoteToken(CFDataRef token) CF_RETURNS_RETAINED;

typedef struct {
    int32_t id;
    int32_t state;
    float x;
    float y;
} WMTouch;

typedef void (*WMTouchFrameHandler)(const WMTouch *touches, int32_t count, double timestamp, void *context);

bool wm_multitouch_start(WMTouchFrameHandler handler, void *context);
void wm_multitouch_stop(void);

// With `full_resolution` the picture has the pixels of the display, else one pixel per point.
CGImageRef wm_capture_window(uint32_t window_id, bool full_resolution) CF_RETURNS_RETAINED;

int32_t wm_window_space(uint32_t window_id);

void wm_set_system_cmd_tab(bool enabled);

/// Presses "Switch to Desktop N" of macOS (1 to 16), also when it is off in System Settings: the Dock slides straight to that
/// desktop, past the ones between. `false` when it cannot. The key events carry the tag.
bool wm_press_desktop_shortcut(int number, int64_t event_tag);

/// Blurs what is behind the see-through pixels of a window of this process. 0 is no blur.
void wm_set_window_blur(uint32_t window_id, int32_t radius);

int32_t wm_spaces_support(void);

CFArrayRef wm_spaces_copy_displays(void) CF_RETURNS_RETAINED;

uint64_t wm_create_space(CFStringRef display_uuid);

uint64_t wm_space_of_window(uint32_t window_id);

bool wm_move_windows_to_space(const uint32_t *window_ids, int count, uint64_t space);

/// A Space of this process that shows on every desktop, over the ones with a lower level. The desktops have level 0. macOS removes
/// it when the process ends, and its windows go back to a desktop. 0 when this macOS cannot do it (`wm_spaces_support` & 8).
uint64_t wm_layer_create(void);
void wm_layer_set_level(uint64_t space, int32_t level);
/// Moves the window out of every other Space.
void wm_layer_add(uint64_t space, uint32_t window_id);
/// Moves the window from the layer to `desktop`.
void wm_layer_remove(uint64_t space, uint32_t window_id, uint64_t desktop);
bool wm_layer_holds(uint64_t space, uint32_t window_id);
/// Takes the window out of every Space but this one. `true` when there was another.
bool wm_layer_keep_only(uint64_t space, uint32_t window_id);
/// macOS draws the windows of the layer this far from their own place, and takes clicks there. Their apps do not know it.
void wm_layer_shift(uint64_t space, double dx, double dy);
/// The frame that the app gave the window, whatever the layer does with it.
bool wm_window_frame(uint32_t window_id, CGRect *frame);
/// Makes the app the front one, with this window. The Accessibility API does not do it for a window that is on no desktop.
void wm_bring_to_front(pid_t pid, uint32_t window_id);

bool wm_can_batch_space_swipes(void);
/// While on, a desktop switch sends a swipe that jumps to the end at a very high velocity, so the Dock plays no slide.
void wm_set_instant_space_switch(bool on);

bool wm_switch_space_index(int from_index, int to_index, uint32_t display);

#endif
