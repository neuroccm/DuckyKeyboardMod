import Foundation

/// USB HID Usage codes formatted for macOS `UserKeyMapping` (`(usagePage << 32) | usageID`),
/// covering Keyboard/Keypad Page (`0x07` → `0x700000000`) and Consumer Page (`0x0C` → `0xC00000000`),
/// per Apple Technical Note TN2450 and `IOHIDUsageTables.h`.
public enum HIDKeyCode: UInt64, CaseIterable, Codable, Sendable, Identifiable {
    // Keyboard/Keypad Page (0x07) — Modifiers
    case leftControl   = 0x7000000E0
    case leftShift     = 0x7000000E1
    case leftAlt       = 0x7000000E2 // Option on macOS
    case leftCommand   = 0x7000000E3 // Windows / GUI key on PC
    case rightControl  = 0x7000000E4
    case rightShift    = 0x7000000E5
    case rightAlt      = 0x7000000E6 // Option on macOS
    case rightCommand  = 0x7000000E7 // Windows / GUI key on PC

    // Keyboard/Keypad Page (0x07) — Navigation, Editing & Function Keys
    case capsLock      = 0x700000039
    case escape        = 0x700000029
    case graveTilde    = 0x700000035 // ` ~
    case isoSection    = 0x700000064 // Non-US \ / | (§ ± on ISO Mac)
    case application   = 0x700000065 // PC Menu / Context key

    case printScreen   = 0x700000046
    case scrollLock    = 0x700000047
    case pauseBreak    = 0x700000048
    case insert        = 0x700000049 // Ducky One 2 SF: Fn + Del
    case home          = 0x70000004A // Ducky One 2 SF: Fn + PgUp
    case pageUp        = 0x70000004B
    case forwardDelete = 0x70000004C
    case end           = 0x70000004D // Ducky One 2 SF: Fn + PgDn
    case pageDown      = 0x70000004E

    case f13           = 0x700000068
    case f14           = 0x700000069
    case f15           = 0x70000006A
    case f19           = 0x70000006E // Dedicated internal trigger key for native Mission Control tap
    case help          = 0x700000075

    // Consumer Page (0x0C) — Audio & System Controls
    case volumeUp       = 0xC000000E9 // kHIDUsage_Csmr_VolumeIncrement
    case volumeDown     = 0xC000000EA // kHIDUsage_Csmr_VolumeDecrement
    case missionControl = 0xC0000029F // kHIDUsage_Csmr_ACDesktopShowAllWindows

    public var id: UInt64 { rawValue }

    public var hexString: String {
        String(format: "0x%llX", rawValue)
    }

    public var pcLabel: String {
        switch self {
        case .leftControl:    return "Left Ctrl"
        case .leftShift:      return "Left Shift"
        case .leftAlt:        return "Left Alt"
        case .leftCommand:    return "Left Win"
        case .rightControl:   return "Right Ctrl"
        case .rightShift:     return "Right Shift"
        case .rightAlt:       return "Right Alt"
        case .rightCommand:   return "Right Win"
        case .capsLock:       return "Caps Lock"
        case .escape:         return "Escape"
        case .graveTilde:     return "` / ~"
        case .isoSection:     return "ISO § / ±"
        case .application:    return "Menu (App)"
        case .printScreen:    return "Print Screen"
        case .scrollLock:     return "Scroll Lock"
        case .pauseBreak:     return "Pause / Break"
        case .insert:         return "Fn + Del (Insert)"
        case .home:           return "Fn + PgUp (Home)"
        case .pageUp:         return "Page Up"
        case .forwardDelete:  return "Delete"
        case .end:            return "Fn + PgDn (End)"
        case .pageDown:       return "Page Down"
        case .f13:            return "F13"
        case .f14:            return "F14"
        case .f15:            return "F15"
        case .f19:            return "F19"
        case .help:           return "Help"
        case .volumeUp:       return "Volume Up"
        case .volumeDown:     return "Volume Down"
        case .missionControl: return "Mission Control"
        }
    }

    public var macLabel: String {
        switch self {
        case .leftControl:    return "Left ⌃ Control"
        case .leftShift:      return "Left ⇧ Shift"
        case .leftAlt:        return "Left ⌥ Option"
        case .leftCommand:    return "Left ⌘ Command"
        case .rightControl:   return "Right ⌃ Control"
        case .rightShift:     return "Right ⇧ Shift"
        case .rightAlt:       return "Right ⌥ Option"
        case .rightCommand:   return "Right ⌘ Command"
        case .capsLock:       return "⇪ Caps Lock"
        case .escape:         return "⎋ Escape"
        case .graveTilde:     return "` / ~"
        case .isoSection:     return "§ / ±"
        case .application:    return "Menu (App)"
        case .printScreen:    return "Print Screen"
        case .scrollLock:     return "Scroll Lock"
        case .pauseBreak:     return "Pause"
        case .insert:         return "Insert"
        case .home:           return "Home"
        case .pageUp:         return "Page Up"
        case .forwardDelete:  return "Forward Delete"
        case .end:            return "End"
        case .pageDown:       return "Page Down"
        case .f13:            return "F13"
        case .f14:            return "F14"
        case .f15:            return "F15"
        case .f19:            return "Mission Control (via F19)"
        case .help:           return "Help"
        case .volumeUp:       return "Volume Up"
        case .volumeDown:     return "Volume Down"
        case .missionControl: return "Mission Control"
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
    public var mapFnPageUpDownToVolume: Bool
    public var mapFnDeleteToMissionControl: Bool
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
        mapFnPageUpDownToVolume: Bool = true,
        mapFnDeleteToMissionControl: Bool = true,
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
        self.mapFnPageUpDownToVolume = mapFnPageUpDownToVolume
        self.mapFnDeleteToMissionControl = mapFnDeleteToMissionControl
        self.menuKeyBehavior = menuKeyBehavior
        self.capsLockBehavior = capsLockBehavior
        self.swapIsoSectionAndGrave = swapIsoSectionAndGrave
        self.matchAnyDuckyUSBKeyboard = matchAnyDuckyUSBKeyboard
        self.restorePCMappingOnQuit = restorePCMappingOnQuit
    }

    /// Backward-compatible decoder so upgrades from Build 1/2 seamlessly enable the new Fn shortcuts.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        autoMapOnConnect = try container.decodeIfPresent(Bool.self, forKey: .autoMapOnConnect) ?? true
        swapLeftAltAndCommand = try container.decodeIfPresent(Bool.self, forKey: .swapLeftAltAndCommand) ?? true
        swapRightAltAndCommand = try container.decodeIfPresent(Bool.self, forKey: .swapRightAltAndCommand) ?? true
        mapPrintScreenClusterToF13F15 = try container.decodeIfPresent(Bool.self, forKey: .mapPrintScreenClusterToF13F15) ?? true
        mapFnPageUpDownToVolume = try container.decodeIfPresent(Bool.self, forKey: .mapFnPageUpDownToVolume) ?? true
        mapFnDeleteToMissionControl = try container.decodeIfPresent(Bool.self, forKey: .mapFnDeleteToMissionControl) ?? true
        menuKeyBehavior = try container.decodeIfPresent(MenuKeyBehavior.self, forKey: .menuKeyBehavior) ?? .rightCommand
        capsLockBehavior = try container.decodeIfPresent(CapsLockBehavior.self, forKey: .capsLockBehavior) ?? .unchanged
        swapIsoSectionAndGrave = try container.decodeIfPresent(Bool.self, forKey: .swapIsoSectionAndGrave) ?? false
        matchAnyDuckyUSBKeyboard = try container.decodeIfPresent(Bool.self, forKey: .matchAnyDuckyUSBKeyboard) ?? false
        restorePCMappingOnQuit = try container.decodeIfPresent(Bool.self, forKey: .restorePCMappingOnQuit) ?? true
    }

    /// Generates the deduplicated list of `KeyMappingRule` entries for macOS HID remapping.
    /// - Parameter useF19ForMissionControl: When `true` (Accessibility event tap active), maps Ducky `Fn + Del`
    ///   (`Insert`) to `F19` so `MissionControlHotkeyMonitor` launches Mission Control reliably on all macOS versions.
    ///   When `false`, falls back to Consumer Page `ACDesktopShowAllWindows` (`0xC0000029F`) directly in `hidutil`.
    public func activeRules(useF19ForMissionControl: Bool = false) -> [KeyMappingRule] {
        var rules: [KeyMappingRule] = []

        if swapLeftAltAndCommand {
            rules.append(KeyMappingRule(source: .leftAlt, destination: .leftCommand))
            rules.append(KeyMappingRule(source: .leftCommand, destination: .leftAlt))
        }

        if swapRightAltAndCommand {
            rules.append(KeyMappingRule(source: .rightAlt, destination: .rightCommand))
            rules.append(KeyMappingRule(source: .rightCommand, destination: .rightAlt))
        }

        if mapFnPageUpDownToVolume {
            // Ducky One 2 SF Fn + PgUp emits Home (0x4A); Fn + PgDn emits End (0x4D).
            rules.append(KeyMappingRule(source: .home, destination: .volumeUp))
            rules.append(KeyMappingRule(source: .end, destination: .volumeDown))
        }

        if mapFnDeleteToMissionControl {
            // Ducky One 2 SF Fn + Del emits Insert (0x49).
            let target: HIDKeyCode = useF19ForMissionControl ? .f19 : .missionControl
            rules.append(KeyMappingRule(source: .insert, destination: target))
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
