import AppKit

enum ArchiveWheelTrigger: String, CaseIterable {
    case off, rightControl, leftControl, rightOption, leftOption, rightCommand, leftCommand

    var keyCode: UInt16? {
        switch self {
        case .off: nil
        case .rightControl: 62
        case .leftControl: 59
        case .rightOption: 61
        case .leftOption: 58
        case .rightCommand: 54
        case .leftCommand: 55
        }
    }

    var modifier: NSEvent.ModifierFlags {
        switch self {
        case .rightControl, .leftControl: .control
        case .rightOption, .leftOption: .option
        case .rightCommand, .leftCommand: .command
        case .off: []
        }
    }

    // Device-specific modifier flags from IOKit/hidsystem/IOLLEvent.h.
    var sideMasks: (chosen: UInt, opposite: UInt) {
        switch self {
        case .off: (0, 0)
        case .rightControl: (0x2000, 0x01)
        case .leftControl: (0x01, 0x2000)
        case .rightOption: (0x40, 0x20)
        case .leftOption: (0x20, 0x40)
        case .rightCommand: (0x10, 0x08)
        case .leftCommand: (0x08, 0x10)
        }
    }

    func pressState(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool? {
        guard keyCode == self.keyCode else { return nil }
        let held = flags.intersection([.shift, .control, .option, .command, .function])
        let sides = sideMasks
        guard held.subtracting(modifier).isEmpty, flags.rawValue & sides.opposite == 0 else { return nil }
        // The key code identifies the side even when a keyboard driver omits
        // device-specific side bits. Use the standard modifier bit in that case.
        if flags.rawValue & sides.chosen != 0 { return true }
        return held.contains(modifier)
    }
}

struct ArchiveWheelKey: Codable, Equatable {
    let keyCode: UInt16
    let modifiers: UInt
    let label: String

    private static let modifierSymbols: [(NSEvent.ModifierFlags, String)] = [
        (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")
    ]
    private static let supportedModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init?(event: NSEvent) {
        guard event.type == .keyDown, !event.isARepeat, event.keyCode != 53 else { return nil }
        let modifiers = event.modifierFlags.intersection(Self.supportedModifiers)
        guard !modifiers.intersection([.control, .option, .command]).isEmpty else { return nil }
        let special: [UInt16: String] = [36: "↩", 48: "⇥", 49: "␣", 51: "⌫", 76: "⌤", 117: "⌦",
                                          123: "←", 124: "→", 125: "↓", 126: "↑"]
        let label: String
        if let title = special[event.keyCode] {
            label = title
        } else if let key = event.specialKey, (NSEvent.SpecialKey.f1.rawValue...NSEvent.SpecialKey.f20.rawValue).contains(key.rawValue) {
            label = "F\(key.rawValue - NSEvent.SpecialKey.f1.rawValue + 1)"
        } else if let characters = event.charactersIgnoringModifiers, let first = characters.first,
                  !first.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            label = String(first).uppercased()
        } else {
            return nil
        }
        self.label = label
        self.keyCode = event.keyCode
        self.modifiers = modifiers.rawValue
    }

    var keycaps: [String] {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        return Self.modifierSymbols.compactMap { flags.contains($0.0) ? $0.1 : nil } + [label]
    }

}

struct ArchiveWheelDoubleTap {
    private var pressedAt: TimeInterval?
    private var firstRelease: TimeInterval?

    mutating func reset() { self = Self() }

    mutating func update(isDown: Bool, at timestamp: TimeInterval, interval: TimeInterval = 0.45) -> Bool {
        let tapWindow = min(max(interval, 0.35), 0.55)
        if isDown {
            if pressedAt != nil { return false }
            if let firstRelease, !(0...tapWindow).contains(timestamp - firstRelease) {
                self.firstRelease = nil
            }
            pressedAt = timestamp
            return false
        }
        guard let pressedAt else { return false }
        self.pressedAt = nil
        guard (0...tapWindow).contains(timestamp - pressedAt) else {
            reset()
            return false
        }
        if firstRelease != nil {
            reset()
            return true
        }
        firstRelease = timestamp
        return false
    }
}
