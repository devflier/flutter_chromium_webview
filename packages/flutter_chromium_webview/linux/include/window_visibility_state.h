#ifndef FLUTTER_CHROMIUM_WEBVIEW_WINDOW_VISIBILITY_STATE_H_
#define FLUTTER_CHROMIUM_WEBVIEW_WINDOW_VISIBILITY_STATE_H_

#include <gdk/gdk.h>

namespace flutter_chromium_webview {

// Tracks GTK3 toplevel visibility across both X11 and Wayland backends.
//
// On X11, minimizing emits GDK_WINDOW_STATE_ICONIFIED.
// On GNOME Wayland (Mutter + GTK 3.24), xdg_toplevel::state::suspended does not
// set GDK_WINDOW_STATE_ICONIFIED; instead GTK emits visibility-notify-event
// with GDK_VISIBILITY_FULLY_OBSCURED while clearing GDK_WINDOW_STATE_FOCUSED,
// and emits GDK_VISIBILITY_UNOBSCURED / GDK_VISIBILITY_PARTIAL upon restore.
//
// Combining window-state, visibility-notify, and map/unmap events suspends
// unnecessary off-screen CEF rendering when the toplevel is minimized,
// withdrawn/unmapped, on another workspace, or fully occluded while unfocused,
// while preserving active rendering when visible side-by-side and guarding
// against stale obscure notifications on a focused toplevel.
struct WindowVisibilityState {
  bool mapped = true;
  bool iconified = false;
  bool withdrawn = false;
  bool focused = true;
  bool fully_obscured = false;

  void OnWindowStateChanged(GdkWindowState new_state) {
    iconified = (new_state & GDK_WINDOW_STATE_ICONIFIED) != 0;
    withdrawn = (new_state & GDK_WINDOW_STATE_WITHDRAWN) != 0;
    focused = (new_state & GDK_WINDOW_STATE_FOCUSED) != 0;
    if (focused && !iconified && !withdrawn) {
      fully_obscured = false;
    }
  }

  void OnVisibilityChanged(GdkVisibilityState state) {
    fully_obscured = (state == GDK_VISIBILITY_FULLY_OBSCURED);
  }

  void OnMap() {
    mapped = true;
    withdrawn = false;
    fully_obscured = false;
  }

  void OnUnmap() {
    mapped = false;
  }

  bool IsSuspended() const {
    if (!mapped || iconified || withdrawn) {
      return true;
    }
    if (fully_obscured && !focused) {
      return true;
    }
    return false;
  }
};

}  // namespace flutter_chromium_webview

#endif  // FLUTTER_CHROMIUM_WEBVIEW_WINDOW_VISIBILITY_STATE_H_
