import Carbon
import CoreGraphics

/// What a key types in the keyboard layout of now, with the dead keys: `´` and then `a` is `á`. The text of a `CGEvent` in a tap does
/// not join the two.
@MainActor
public struct KeyTranslator {
    private var deadKeys: UInt32 = 0

    public init() {}

    /// Forgets a dead key that waits for its letter.
    public mutating func reset() { deadKeys = 0 }

    /// The text of a key press. Empty for a dead key, and for a key that types nothing.
    public mutating func text(keyCode: Int, flags: CGEventFlags) -> String {
        var modifiers = 0
        if flags.contains(.maskShift) { modifiers |= shiftKey }
        if flags.contains(.maskAlphaShift) { modifiers |= alphaLock }
        if flags.contains(.maskAlternate) { modifiers |= optionKey }
        return Self.translate(keyCode, modifiers: modifiers, deadKeys: &deadKeys)
    }

    /// The key that types `character` without modifiers: `v` is another key on Dvorak.
    public static func keyCode(typing character: Character) -> Int? {
        (0..<128).first { code in
            var deadKeys: UInt32 = 0
            return translate(code, modifiers: 0, deadKeys: &deadKeys) == String(character)
        }
    }

    private static func translate(_ code: Int, modifiers: Int, deadKeys: inout UInt32) -> String {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "" }
        let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(layout) else { return "" }
        var length = 0
        var units = [UniChar](repeating: 0, count: 8)
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
            UCKeyTranslate($0, UInt16(code), UInt16(kUCKeyActionDown), UInt32(modifiers >> 8), UInt32(LMGetKbdType()), 0, &deadKeys, units.count, &length, &units)
        }
        return status == noErr ? String(decoding: units[..<length], as: UTF16.self) : ""
    }
}
