import AppKit
import Carbon
import Foundation
import FuzzyFinderCore

public enum HotKeyPreset: String, CaseIterable, Identifiable, Sendable {
    case optionSpace = "optionSpace"
    case commandShiftF = "commandShiftF"
    case controlSpace = "controlSpace"
    case commandShiftSpace = "commandShiftSpace"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .commandShiftF: return "⌘ ⇧ F"
        case .controlSpace: return "⌃ Space"
        case .commandShiftSpace: return "⌘ ⇧ Space"
        }
    }

    public var keyCode: UInt32 {
        switch self {
        case .optionSpace, .controlSpace, .commandShiftSpace:
            return UInt32(kVK_Space)
        case .commandShiftF:
            return UInt32(kVK_ANSI_F)
        }
    }

    public var modifiers: UInt32 {
        switch self {
        case .optionSpace:
            return UInt32(optionKey)
        case .commandShiftF:
            return UInt32(cmdKey | shiftKey)
        case .controlSpace:
            return UInt32(controlKey)
        case .commandShiftSpace:
            return UInt32(cmdKey | shiftKey)
        }
    }
}

/// Registers a system-wide macOS hotkey using Carbon HIToolbox (requires no Accessibility permission).
@MainActor
public final class GlobalHotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var handler: (@MainActor () -> Void)?

    public init() {}

    deinit {
        unregisterSync()
    }

    public func register(preset: HotKeyPreset, handler: @escaping @MainActor () -> Void) {
        unregister()
        self.handler = handler

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            GlobalHotKeyManager.carbonCallback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
        guard status == noErr else { return }

        let hotKeyID = EventHotKeyID(signature: OSType(0x465A4644), id: 1) // 'FZFD'
        RegisterEventHotKey(
            preset.keyCode,
            preset.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    public func unregister() {
        unregisterSync()
        handler = nil
    }

    private nonisolated func unregisterSync() {
        // Safe to call during teardown; references are only mutated from MainActor.
        MainActor.assumeIsolated {
            if let hotKeyRef {
                UnregisterEventHotKey(hotKeyRef)
                self.hotKeyRef = nil
            }
            if let eventHandlerRef {
                RemoveEventHandler(eventHandlerRef)
                self.eventHandlerRef = nil
            }
        }
    }

    fileprivate func fire() {
        handler?()
    }

    private static let carbonCallback: EventHandlerUPP = { _, _, userData in
        guard let userData else { return noErr }
        let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        Task { @MainActor in
            manager.fire()
        }
        return noErr
    }
}
