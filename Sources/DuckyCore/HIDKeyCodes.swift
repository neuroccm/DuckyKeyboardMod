import Foundation

/// USB HID Usage Page 0x07 (Keyboard/Keypad) codes formatted for macOS `UserKeyMapping`
/// (`0x700000000 | usageID`), per Apple Technical Note TN2450.
public enum HIDKeyCode: UInt64, CaseIterable, Codable, Sendable, Identifiable {
    case leftControl   = 0x7000000E0
    case leftShift     = 0x7000000E1
    case leftAlt       = 0x7000000E2 // Option on macOS
    case leftCommand   = 0x7000000E3 // Windows / GUI key on PC
    case rightControl  = 0x7000000E4
    case rightShift    = 0x7000000E5
    case rightAlt      = 0x7000000E6 // Option on macOS
    case rightCommand  = 0x7000000E7 // Windows / GUI key on PC

    case capsLock      = 0x700000039
    case escape        = 0x700000029
    case graveTilde    = 0x700000035 // ` ~
    case isoSection    = 0x700000064 // Non-US \ / | (§ ± on ISO Mac)
    case application   = 0x700000065 // PC Menu / Context key

    case printScreen   = 0x700000046
    case scrollLock    = 0x700000047
    case pauseBreak    = 0x700000048
    case insert        = 0x700000049

    case f13           = 0x700000068
    case f14           = 0x700000069
    case f15           = 0x70000006A
    case help          = 0x700000075

    public var id: UInt64 { rawValue }

    public var hexString: String {
        String(format: "0x%llX", rawValue)
    }

    public var pcLabel: String {
        switch self {
        case .leftControl:  return "Left Ctrl"
        case .leftShift:    return "Left Shift"
        case .leftAlt:      return "Left Alt"
        case .leftCommand:  return "Left Win"
        case .rightControl: return "Right Ctrl"
        case .rightShift:   return "Right Shift"
        case .rightAlt:     return "Right Alt"
        case .rightCommand: return "Right Win"
        case .capsLock:     return "Caps Lock"
        case .escape:       return "Escape"
        case .graveTilde:   return "` / ~"
        case .isoSection:   return "ISO § / ±"
        case .application:  return "Menu (App)"
        case .printScreen:  return "Print Screen"
        case .scrollLock:   return "Scroll Lock"
        case .pauseBreak:   return "Pause / Break"
        case .insert:       return "Insert"
        case .f13:          return "F13"
        case .f14:          return "F14"
        case .f15:          return "F15"
        case .help:         return "Help"
        }
    }

    public var macLabel: String {
        switch self {
        case .leftControl:  return "Left ⌃ Control"
        case .leftShift:    return "Left ⇧ Shift"
        case .leftAlt:      return "Left ⌥ Option"
        case .leftCommand:  return "Left ⌘ Command"
        case .rightControl: return "Right ⌃ Control"
        case .rightShift:   return "Right ⇧ Shift"
        case .rightAlt:     return "Right ⌥ Option"
        case .rightCommand: return "Right ⌘ Command"
        case .capsLock:     return "⇪ Caps Lock"
        case .escape:       return "⎋ Escape"
        case .graveTilde:   return "` / ~"
        case .isoSection:   return "§ / ±"
        case .application:  return "Menu (App)"
        case .printScreen:  return "Print Screen"
        case .scrollLock:   return "Scroll Lock"
        case .pauseBreak:   return "Pause"
        case .insert:       return "Insert"
        case .f13:          return "F13"
        case .f14:          return "F14"
        case .f15:          return "F15"
        case .help:         return "Help"
        }
    }
}

/// A single directional key remapping sent to macOS `UserKeyMapping`.
public struct KeyMappingRule: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let source: HIDKeyCode
    public let destination: HIDKeyCode

    public var id: String {
        "\(source.rawValue)->\(destination.rawValue)"
    }

    public init(source: HIDKeyCode, destination: HIDKeyCode) {
        self.source = source
        self.destination = destination
    }

    /// Representation required by macOS `hidutil property --set '{"UserKeyMapping": ...}'`.
    public var hidUtilDictionary: [String: UInt64] {
        [
            "HIDKeyboardModifierMappingSrc": source.rawValue,
            "HIDKeyboardModifierMappingDst": destination.rawValue
        ]
    }

    public var summary: String {
        "\(source.pcLabel) → \(destination.macLabel)"
    }
}

public enum CapsLockBehavior: String, CaseIterable, Codable, Sendable, Identifiable {
    case unchanged
    case escape
    case leftControl

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .unchanged:   return "Unchanged"
        case .escape:      return "⎋ Escape"
        case .leftControl: return "⌃ Left Control"
        }
    }
}

public enum MenuKeyBehavior: String, CaseIterable, Codable, Sendable, Identifiable {
    case unchanged
    case rightCommand
    case rightOption

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .unchanged:    return "Unchanged"
        case .rightCommand: return "Right ⌘ Command"
        case .rightOption:  return "Right ⌥ Option"
        }
    }
}

/// User-configurable PC-to-Mac mapping preferences, persisted in `UserDefaults`.
public struct MappingSettings: Codable, Equatable, Sendable {
    public var autoMapOnConnect: Bool
    public var swapLeftAltAndCommand: Bool
    public var swapRightAltAndCommand: Bool
    public var mapPrintScreenClusterToF13F15: Bool
    public var menuKeyBehavior: MenuKeyBehavior
    public var capsLockBehavior: CapsLockBehavior
    public var swapIsoSectionAndGrave: Bool
    public var matchAnyDuckyUSBKeyboard: Bool
    public var restorePCMappingOnQuit: Bool

    public static let defaultsKey = "com.duckykeyboardmod.mappingSettings.v1"

    public init(
        autoMapOnConnect: Bool = true,
        swapLeftAltAndCommand: Bool = true,
        swapRightAltAndCommand: Bool = true,
        mapPrintScreenClusterToF13F15: Bool = true,
        menuKeyBehavior: MenuKeyBehavior = .rightCommand,
        capsLockBehavior: CapsLockBehavior = .unchanged,
        swapIsoSectionAndGrave: Bool = false,
        matchAnyDuckyUSBKeyboard: Bool = false,
        restorePCMappingOnQuit: Bool = true
    ) {
        self.autoMapOnConnect = autoMapOnConnect
        self.swapLeftAltAndCommand = swapLeftAltAndCommand
        self.swapRightAltAndCommand = swapRightAltAndCommand
        self.mapPrintScreenClusterToF13F15 = mapPrintScreenClusterToF13F15
        self.menuKeyBehavior = menuKeyBehavior
        self.capsLockBehavior = capsLockBehavior
        self.swapIsoSectionAndGrave = swapIsoSectionAndGrave
        self.matchAnyDuckyUSBKeyboard = matchAnyDuckyUSBKeyboard
        self.restorePCMappingOnQuit = restorePCMappingOnQuit
    }

    /// Generates the deduplicated list of `KeyMappingRule` entries for macOS HID remapping.
    public func activeRules() -> [KeyMappingRule] {
        var rules: [KeyMappingRule] = []

        if swapLeftAltAndCommand {
            rules.append(KeyMappingRule(source: .leftAlt, destination: .leftCommand))
            rules.append(KeyMappingRule(source: .leftCommand, destination: .leftAlt))
        }

        if swapRightAltAndCommand {
            rules.append(KeyMappingRule(source: .rightAlt, destination: .rightCommand))
            rules.append(KeyMappingRule(source: .rightCommand, destination: .rightAlt))
        }

        if mapPrintScreenClusterToF13F15 {
            rules.append(KeyMappingRule(source: .printScreen, destination: .f13))
            rules.append(KeyMappingRule(source: .scrollLock, destination: .f14))
            rules.append(KeyMappingRule(source: .pauseBreak, destination: .f15))
        }

        switch menuKeyBehavior {
        case .unchanged:
            break
        case .rightCommand:
            rules.append(KeyMappingRule(source: .application, destination: .rightCommand))
        case .rightOption:
            rules.append(KeyMappingRule(source: .application, destination: .rightAlt))
        }

        switch capsLockBehavior {
        case .unchanged:
            break
        case .escape:
            rules.append(KeyMappingRule(source: .capsLock, destination: .escape))
        case .leftControl:
            rules.append(KeyMappingRule(source: .capsLock, destination: .leftControl))
        }

        if swapIsoSectionAndGrave {
            rules.append(KeyMappingRule(source: .isoSection, destination: .graveTilde))
            rules.append(KeyMappingRule(source: .graveTilde, destination: .isoSection))
        }

        // Guard against duplicate source usages if rules are ever extended.
        var seenSources = Set<HIDKeyCode>()
        return rules.filter { seenSources.insert($0.source).inserted }
    }

    public static func load(from userDefaults: UserDefaults = .standard) -> MappingSettings {
        guard let data = userDefaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(MappingSettings.self, from: data) else {
            return MappingSettings()
        }
        return decoded
    }

    public func save(to userDefaults: UserDefaults = .standard) {
        if let encoded = try? JSONEncoder().encode(self) {
            userDefaults.set(encoded, forKey: Self.defaultsKey)
        }
    }
}
