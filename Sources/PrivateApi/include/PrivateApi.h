#ifndef WM_PRIVATE_API_H
#define WM_PRIVATE_API_H

#include <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>
#include <stdint.h>

AXError _AXUIElementGetWindow(AXUIElementRef element, uint32_t *identifier);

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

bool wm_can_batch_space_swipes(void);
/// While on, a desktop switch sends a swipe that jumps to the end at a very high velocity, so the Dock plays no slide.
void wm_set_instant_space_switch(bool on);

bool wm_switch_space_index(int from_index, int to_index, uint32_t display);

#endif
