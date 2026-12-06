import Foundation
import Testing
@testable import DuckyCore

@Suite("DuckyDeviceMatcher")
struct DuckyDeviceMatcherTests {
    private let matcher = DuckyDeviceMatcher()

    @Test("Matches Ducky One2 SF RGB connected over USB")
    func matchesDuckyOne2SFRGBOnUSB() {
        let device = HIDKeyboardDevice(
            productName: "Ducky One2 SF RGB",
            vendorID: 0x0416,
            productID: 0x0123,
            locationID: 0x131120,
            transport: "USB",
            serviceRegistryIDs: [0x100008ed0, 0x100008ed6]
        )

        #expect(matcher.evaluate(device) == .duckyOneProductName)
        #expect(matcher.isMatch(device))
    }

    @Test("Matches all Ducky One series naming variants over USB", arguments: [
        "Ducky One",
        "DuckyOne",
        "Ducky One 2 Mini",
        "Ducky One 2 TKL RGB",
        "Ducky One2 SF RGB",
        "Ducky One 3 Daybreak",
        "DUCKY_ONE-3_SF",
        "DuckyOne2"
    ])
    func matchesAllDuckyOneNamingVariants(name: String) {
        let device = HIDKeyboardDevice(
            productName: name,
            vendorID: 0x04D9,
            productID: 0x9999,
            locationID: 1,
            transport: "USB"
        )
        #expect(matcher.isMatch(device))
    }

    @Test("Falls back to known Ducky One USB VendorID/ProductID when product string is generic")
    func matchesKnownDuckyOneUSBIDFallback() {
        let device = HIDKeyboardDevice(
            productName: "USB Keyboard",
            vendorID: 0x0416,
            productID: 0x0123,
            locationID: 0x131120,
            transport: "USB"
        )

        #expect(matcher.evaluate(device) == .knownDuckyOneUSBID)
        #expect(matcher.isMatch(device))
    }

    @Test("Strictly rejects non-USB keyboards even if named Ducky One")
    func rejectsBluetoothKeyboardsEvenIfNamedDuckyOne() {
        let btDucky = HIDKeyboardDevice(
            productName: "Ducky One 3 Bluetooth",
            vendorID: 0x3233,
            productID: 0x6301,
            locationID: 123,
            transport: "Bluetooth"
        )

        #expect(matcher.evaluate(btDucky) == .notUSB(transport: "Bluetooth"))
        #expect(!matcher.isMatch(btDucky))
        #expect(!matcher.isMatch(btDucky, matchAnyDucky: true))
    }

    @Test("Ignores Apple keyboards and unrelated USB HID devices")
    func rejectsAppleAndNonDuckyDevices() {
        let magicKB = HIDKeyboardDevice(
            productName: "Houman’s Magic Keyboard",
            vendorID: 0x004C,
            productID: 0x0322,
            locationID: 0x7b03af54,
            transport: "Bluetooth"
        )
        let gamingMouse = HIDKeyboardDevice(
            productName: "Wired Gaming Mouse",
            vendorID: 0x258A,
            productID: 0x0036,
            locationID: 0x131130,
            transport: "USB"
        )
        let builtIn = HIDKeyboardDevice(
            productName: "Apple Internal Keyboard / Trackpad",
            vendorID: 0x05AC,
            productID: 0x0341,
            locationID: nil,
            transport: "SPI"
        )

        #expect(!matcher.isMatch(magicKB))
        #expect(!matcher.isMatch(gamingMouse))
        #expect(!matcher.isMatch(builtIn))
    }

    @Test("Match-any-Ducky setting toggles support for non-One USB Ducky models")
    func matchAnyDuckyToggleControlsNonOneModels() {
        let shine7 = HIDKeyboardDevice(
            productName: "Ducky Shine 7",
            vendorID: 0x04D9,
            productID: 0x0299,
            locationID: 42,
            transport: "USB"
        )

        #expect(matcher.evaluate(shine7, matchAnyDucky: false) == .notDuckyDevice)
        #expect(!matcher.isMatch(shine7, matchAnyDucky: false))

        #expect(matcher.evaluate(shine7, matchAnyDucky: true) == .anyDuckyProductName)
        #expect(matcher.isMatch(shine7, matchAnyDucky: true))
    }

    @Test("Parses real hidutil NDJSON and deduplicates 6KRO + NKRO keyboard interfaces")
    func ndjsonParsingAndPhysicalDeviceGrouping() throws {
        let sampleNDJSON = """
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":1,"PrimaryUsagePage":12,"IORegistryEntryID":4295003852,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":2,"PrimaryUsagePage":1,"IORegistryEntryID":4295003870,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":6,"PrimaryUsagePage":1,"IORegistryEntryID":4295003856,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":6,"PrimaryUsagePage":1,"IORegistryEntryID":4295003862,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"Product":"Houman’s Magic Keyboard","VendorID":76,"IOClass":"AppleHIDKeyboardEventDriverV2","type":"service","PrimaryUsage":6,"PrimaryUsagePage":1,"IORegistryEntryID":4295003793,"Transport":"Bluetooth","LocationID":2063839060,"ProductID":802}
        """

        let records = HIDUtilBackend.parseNDJSON(sampleNDJSON)
        #expect(records.count == 5)

        let keyboards = HIDKeyboardDevice.groupFromServices(records)
        #expect(keyboards.count == 2)

        let ducky = try #require(keyboards.first { $0.productName == "Ducky One2 SF RGB" })
        #expect(ducky.vendorID == 0x0416)
        #expect(ducky.productID == 0x0123)
        #expect(ducky.serviceRegistryIDs == [4295003856, 4295003862])
        #expect(matcher.isMatch(ducky))

        let magic = try #require(keyboards.first { $0.productName.contains("Magic Keyboard") })
        #expect(!matcher.isMatch(magic))
    }
}
