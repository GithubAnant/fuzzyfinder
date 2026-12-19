import Foundation
import ServiceManagement

/// Manages auto-launching FuzzyFinder on macOS login.
/// Uses Apple's native `SMAppService.mainApp` when running from an installed `.app` bundle,
/// with a standard `~/Library/LaunchAgents` plist fallback for ad-hoc or non-registered locations.
public enum LoginItemManager {
    public static let agentLabel = "com.akshat2474.FuzzyFinder.login"

    public static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    public static var isEnabled: Bool {
        if SMAppService.mainApp.status == .enabled {
            return true
        }
        return FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    public static var statusDescription: String {
        switch SMAppService.mainApp.status {
        case .enabled:
            return "Enabled via macOS Login Items"
        case .requiresApproval:
            return "Waiting for approval in System Settings → Login Items"
        default:
            if FileManager.default.fileExists(atPath: launchAgentURL.path) {
                return "Enabled via LaunchAgent"
            }
            return "Disabled"
        }
    }

    @discardableResult
    public static func setEnabled(_ enabled: Bool, appBundleURL: URL? = Bundle.main.bundleURL) -> Bool {
        if enabled {
            return register(appBundleURL: appBundleURL)
        }
        return unregister()
    }

    /// Generates a valid macOS LaunchAgent plist dictionary for launching the `.app` at login.
    public static func buildLaunchAgentPlist(executablePath: String) -> [String: Any] {
        [
            "Label": agentLabel,
            "ProgramArguments": [executablePath, "--login-launch"],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]
    }

    private static func register(appBundleURL: URL?) -> Bool {
        // Prefer Apple's native SMAppService when running from an actual `.app` bundle.
        if let appBundleURL, appBundleURL.pathExtension == "app" {
            do {
                try SMAppService.mainApp.register()
                removeLaunchAgentPlist()
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    return true
                }
            } catch {
                // Fall back to user LaunchAgent below if SMAppService cannot register ad-hoc bundle.
            }
        }
        return writeLaunchAgentPlist(appBundleURL: appBundleURL)
    }

    private static func unregister() -> Bool {
        try? SMAppService.mainApp.unregister()
        removeLaunchAgentPlist()
        return !isEnabled
    }

    private static func writeLaunchAgentPlist(appBundleURL: URL?) -> Bool {
        let executablePath = resolveAppExecutablePath(from: appBundleURL)
        let plist = buildLaunchAgentPlist(executablePath: executablePath)
        let parentDir = launchAgentURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: launchAgentURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func removeLaunchAgentPlist() {
        try? FileManager.default.removeItem(at: launchAgentURL)
    }

    private static func resolveAppExecutablePath(from bundleURL: URL?) -> String {
        if let bundleURL, bundleURL.pathExtension == "app" {
            return bundleURL.appendingPathComponent("Contents/MacOS/FuzzyFinder").path
        }
        let applicationsExec = "/Applications/FuzzyFinder.app/Contents/MacOS/FuzzyFinder"
        if FileManager.default.isExecutableFile(atPath: applicationsExec) {
            return applicationsExec
        }
        return Bundle.main.executablePath ?? applicationsExec
    }
}
