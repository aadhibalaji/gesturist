import Foundation

/// Keyboard modifiers, mirrored locally (rather than importing AppKit's
/// `NSEvent.ModifierFlags`) so this module — and its tests — don't need to
/// link AppKit just to describe an action.
public struct KeyModifiers: OptionSet, Codable, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let control = KeyModifiers(rawValue: 1 << 2)
    public static let shift = KeyModifiers(rawValue: 1 << 3)
}

/// What a recognized gesture actually does on the Mac. Kept as a plain enum
/// (not a closure) so actions are serializable — gesture→action mappings can
/// be persisted alongside gesture templates.
public enum GestureAction: Codable, Equatable, Sendable {
    case launchApp(bundleID: String)
    case runShortcut(name: String)
    case sendKeystroke(keyCode: UInt16, modifiers: KeyModifiers = [])
}
