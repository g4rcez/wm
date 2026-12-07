import Foundation

/// Where macOS has a window that the Accessibility API did not list.
public enum WindowPlace: Sendable, Equatable {
    /// On the active Space.
    case here
    /// On another Space, for example the windows behind a window in native fullscreen.
    case elsewhere
    /// On no Space: the window is closed, or on its way between two Spaces.
    case gone
    /// The private functions that tell are missing.
    case unknown
}

/// How long a window that the Accessibility API does not list may stay missing before it counts as closed, while the system
/// still has it. A window that leaves native fullscreen is on no Space, and not listed, for about a second. An app such as a
/// Chromium browser can also leave a window out of its list for a moment while the system still shows it on the active Space.
public let spaceTransitionGrace: TimeInterval = 2

/// A window that the last scan did not list. The Accessibility API lists only the windows of the active Space, so a window on
/// another Space is not gone: if wm forgot it, it would lose its workspace and its place in the layout, and open again as a new
/// window on the active workspace when the user comes back. An app that could not be read says nothing about its windows either.
/// `goneFor` is how long the window has been missing: one that the system still lists may be on its way between two Spaces, or
/// the app may have left it out of its list for a moment. A window that is really closed leaves the system's list.
/// A hidden app (Cmd-H) is not listed either, but its windows are still there while the system lists them.
public func shouldForgetMissingWindow(
    appUnreadable: Bool, appHidden: Bool, inSystemList: Bool, place: WindowPlace, goneFor: TimeInterval
) -> Bool {
    if place == .elsewhere { return false }
    if (place == .gone || place == .here) && inSystemList && goneFor < spaceTransitionGrace { return false }
    if (appUnreadable || appHidden) && inSystemList { return false }
    return true
}
