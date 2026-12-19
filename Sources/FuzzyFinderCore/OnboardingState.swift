import Foundation

/// Ordered steps in FuzzyFinder's first-launch onboarding guide.
public enum OnboardingStep: Int, CaseIterable, Identifiable, Sendable {
    case welcome = 0
    case setup = 1
    case ready = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .welcome: return "Welcome to FuzzyFinder"
        case .setup: return "Make It Yours"
        case .ready: return "You're Ready"
        }
    }

    public var badgeLabel: String {
        switch self {
        case .welcome: return "Quick Search"
        case .setup: return "System Setup"
        case .ready: return "Shortcuts & Access"
        }
    }

    public var isFirst: Bool { self == .welcome }
    public var isLast: Bool { self == .ready }

    public var next: OnboardingStep {
        OnboardingStep(rawValue: rawValue + 1) ?? self
    }

    public var previous: OnboardingStep {
        OnboardingStep(rawValue: rawValue - 1) ?? self
    }
}

/// Pure launch-eligibility rules for deciding when to auto-present onboarding.
public enum OnboardingPolicy {
    public static let completionDefaultsKey = "hasCompletedOnboarding"

    public static func shouldAutoPresent(
        hasCompleted: Bool,
        isLoginLaunch: Bool,
        openQuickPanelEnv: Bool,
        forceShowEnv: Bool
    ) -> Bool {
        if forceShowEnv { return true }
        if hasCompleted || isLoginLaunch || openQuickPanelEnv { return false }
        return true
    }

    public static func parseInitialStep(from envValue: String?) -> OnboardingStep {
        guard let raw = envValue, let idx = Int(raw), let step = OnboardingStep(rawValue: idx) else {
            return .welcome
        }
        return step
    }
}
