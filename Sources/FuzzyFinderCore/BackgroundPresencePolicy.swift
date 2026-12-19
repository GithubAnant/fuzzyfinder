import Foundation

/// Desired macOS activation policy for FuzzyFinder, decoupled from AppKit for unit testing.
public enum AppPresenceMode: String, Equatable, Sendable {
    case backgroundOnly
    case regularDockApp
}

/// Action to take when the user launches or reopens FuzzyFinder.app.
public enum AppReopenAction: Equatable, Sendable {
    case showQuickPanel
    case showMainWindow
    case staySilent
}

/// Pure policy governing Raycast-style background presence (Dock & Menu Bar visibility)
/// and reopen behavior so FuzzyFinder stays out of the way yet always reachable.
public enum BackgroundPresencePolicy {
    public static let showInDockKey = "showInDock"
    public static let showInMenuBarKey = "showInMenuBar"

    public static let defaultShowInDock = false
    public static let defaultShowInMenuBar = false

    public static func presenceMode(showInDock: Bool) -> AppPresenceMode {
        showInDock ? .regularDockApp : .backgroundOnly
    }

    public static func launchAction(
        isLoginLaunch: Bool,
        hasCompletedOnboarding: Bool,
        showInDock: Bool,
        openPathEnv: Bool,
        openQuickPanelEnv: Bool
    ) -> AppReopenAction {
        if openQuickPanelEnv { return .showQuickPanel }
        if openPathEnv { return .showMainWindow }
        if isLoginLaunch { return .staySilent }
        if !hasCompletedOnboarding { return .staySilent }
        return showInDock ? .showMainWindow : .showQuickPanel
    }

    public static func reopenAction(hasVisibleMainWindow: Bool, showInDock: Bool) -> AppReopenAction {
        if hasVisibleMainWindow { return .showMainWindow }
        return showInDock ? .showMainWindow : .showQuickPanel
    }
}
