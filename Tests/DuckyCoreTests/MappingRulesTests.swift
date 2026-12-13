import Foundation
import Testing
@testable import DuckyCore

@Suite("MappingRules")
struct MappingRulesTests {
    @Test("Default PC-to-Mac settings generate expected Apple HID rules including Volume and leaving Insert untouched")
    func defaultPCToMacMappingRules() {
        let settings = MappingSettings()
        let rules = settings.activeRules()

        // 2 left + 2 right + 2 Fn volume + 3 F13-F15 + 1 Menu = 10 rules
        #expect(rules.count == 10)
        #expect(rules.contains(KeyMappingRule(source: .leftAlt, destination: .leftCommand)))
        #expect(rules.contains(KeyMappingRule(source: .leftCommand, destination: .leftAlt)))
        #expect(rules.contains(KeyMappingRule(source: .rightAlt, destination: .rightCommand)))
        #expect(rules.contains(KeyMappingRule(source: .rightCommand, destination: .rightAlt)))
        #expect(rules.contains(KeyMappingRule(source: .home, destination: .volumeUp)))
        #expect(rules.contains(KeyMappingRule(source: .end, destination: .volumeDown)))
        #expect(rules.contains(KeyMappingRule(source: .printScreen, destination: .f13)))
        #expect(rules.contains(KeyMappingRule(source: .scrollLock, destination: .f14)))
        #expect(rules.contains(KeyMappingRule(source: .pauseBreak, destination: .f15)))
        #expect(rules.contains(KeyMappingRule(source: .application, destination: .rightCommand)))
        #expect(!rules.contains(where: { $0.source == .insert }))

        let uniqueSources = Set(rules.map(\.source))
        #expect(uniqueSources.count == rules.count)
    }

    @Test("Backward-compatible decoding enables Fn volume and Fn+Up Mission Control shortcuts for earlier configs")
    func legacySettingsUpgradeDefaultsNewFnShortcutsOn() throws {
        let legacyJSON = """
        {
          "autoMapOnConnect": true,
          "swapLeftAltAndCommand": true,
          "swapRightAltAndCommand": false,
          "mapPrintScreenClusterToF13F15": true,
          "menuKeyBehavior": "rightCommand",
          "capsLockBehavior": "escape",
          "swapIsoSectionAndGrave": false,
          "matchAnyDuckyUSBKeyboard": false,
          "restorePCMappingOnQuit": true
        }
        """
        let decoded = try JSONDecoder().decode(MappingSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.mapFnPageUpDownToVolume == true)
        #expect(decoded.mapFnUpArrowToMissionControl == true)
        #expect(decoded.capsLockBehavior == .escape)
        #expect(decoded.swapRightAltAndCommand == false)
    }

    @Test("Optional Caps Lock, Menu key, and ISO swap toggles compose cleanly")
    func capsLockAndISORules() {
        let settings = MappingSettings(
            swapLeftAltAndCommand: true,
            swapRightAltAndCommand: false,
            mapPrintScreenClusterToF13F15: false,
            menuKeyBehavior: .rightOption,
            capsLockBehavior: .escape,
            swapIsoSectionAndGrave: true
        )
        let rules = settings.activeRules()

        #expect(rules.contains(KeyMappingRule(source: .capsLock, destination: .escape)))
        #expect(rules.contains(KeyMappingRule(source: .application, destination: .rightAlt)))
        #expect(rules.contains(KeyMappingRule(source: .isoSection, destination: .graveTilde)))
        #expect(rules.contains(KeyMappingRule(source: .graveTilde, destination: .isoSection)))
        #expect(!rules.contains(where: { $0.source == .rightAlt }))
    }

    @Test("Encodes scoped hidutil matching and UserKeyMapping JSON payloads deterministically")
    func hidUtilJSONEncoding() throws {
        let device = HIDKeyboardDevice(
            productName: "Ducky One2 SF RGB",
            vendorID: 1046,
            productID: 291,
            locationID: 1249568,
            transport: "USB"
        )

        let matchJSON = try HIDUtilBackend.encodeMatchingJSON(for: device)
        #expect(
            matchJSON == #"{"LocationID":1249568,"PrimaryUsage":6,"PrimaryUsagePage":1,"ProductID":291,"Transport":"USB","VendorID":1046}"#
        )

        let rules = [
            KeyMappingRule(source: .leftAlt, destination: .leftCommand),
            KeyMappingRule(source: .leftCommand, destination: .leftAlt)
        ]
        let payloadJSON = try HIDUtilBackend.encodeUserKeyMappingJSON(rules: rules)
        #expect(payloadJSON.contains("\"UserKeyMapping\""))
        #expect(payloadJSON.contains("30064771298")) // 0x7000000E2
        #expect(payloadJSON.contains("30064771299")) // 0x7000000E3

        let readable = HIDUtilBackend.encodeReadableUserKeyMappingJSON(rules: rules)
        #expect(
            readable == #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0x7000000E2,"HIDKeyboardModifierMappingDst":0x7000000E3},{"HIDKeyboardModifierMappingSrc":0x7000000E3,"HIDKeyboardModifierMappingDst":0x7000000E2}]}"#
        )
    }

    @Test("Detects active vs empty UserKeyMapping from hidutil --get output")
    func parseHasActiveUserKeyMapping() {
        let nullOutput = """
        RegistryID  Key                   Value
        100008ed0   UserKeyMapping   (null)
        100008ed6   UserKeyMapping   (null)
        """
        #expect(!HIDUtilBackend.parseHasActiveUserKeyMapping(nullOutput))

        let activeOutput = """
        RegistryID  Key                   Value
        100008ed0   UserKeyMapping   (
            {
                HIDKeyboardModifierMappingDst = 30064771299;
                HIDKeyboardModifierMappingSrc = 30064771298;
            }
        )
        """
        #expect(HIDUtilBackend.parseHasActiveUserKeyMapping(activeOutput))

        let partialNullOutput = """
        RegistryID  Key                   Value
        100008ed0   UserKeyMapping   (
            {
                HIDKeyboardModifierMappingDst = 30064771299;
                HIDKeyboardModifierMappingSrc = 30064771298;
            }
        )
        100008ed6   UserKeyMapping   (null)
        """
        #expect(!HIDUtilBackend.parseHasActiveUserKeyMapping(partialNullOutput))

        let partialEmptyArrayOutput = """
        RegistryID  Key                   Value
        100008ed0   UserKeyMapping   (
            {
                HIDKeyboardModifierMappingDst = 30064771299;
                HIDKeyboardModifierMappingSrc = 30064771298;
            }
        )
        100008ed6   UserKeyMapping   (
        )
        """
        #expect(!HIDUtilBackend.parseHasActiveUserKeyMapping(partialEmptyArrayOutput))

        let bothActiveOutput = """
        RegistryID  Key                   Value
        100008ed0   UserKeyMapping   (
            {
                HIDKeyboardModifierMappingDst = 30064771299;
                HIDKeyboardModifierMappingSrc = 30064771298;
            }
        )
        100008ed6   UserKeyMapping   (
            {
                HIDKeyboardModifierMappingDst = 30064771299;
                HIDKeyboardModifierMappingSrc = 30064771298;
            }
        )
        """
        #expect(HIDUtilBackend.parseHasActiveUserKeyMapping(bothActiveOutput))
        #expect(!HIDUtilBackend.parseHasActiveUserKeyMapping(""))
    }

    @Test("Persists and reloads MappingSettings cleanly in UserDefaults")
    func settingsUserDefaultsPersistence() throws {
        let suiteName = "com.duckykeyboardmod.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let custom = MappingSettings(
            autoMapOnConnect: false,
            swapLeftAltAndCommand: true,
            swapRightAltAndCommand: false,
            mapPrintScreenClusterToF13F15: false,
            mapFnPageUpDownToVolume: false,
            mapFnUpArrowToMissionControl: false,
            menuKeyBehavior: .unchanged,
            capsLockBehavior: .leftControl,
            swapIsoSectionAndGrave: true,
            matchAnyDuckyUSBKeyboard: true,
            restorePCMappingOnQuit: false
        )
        custom.save(to: defaults)

        let reloaded = MappingSettings.load(from: defaults)
        #expect(reloaded == custom)
    }
}
