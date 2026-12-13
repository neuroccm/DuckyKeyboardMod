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
        "Ducky One 2",
        "Ducky One 2 RGB",
        "Ducky One 2 RGB TKL",
        "Ducky One 2 Mini",
        "Ducky One 2 TKL RGB",
        "Ducky One2 SF RGB",
        "Ducky One2RGB",
        "Ducky One2Mini",
        "Ducky One2SF",
        "Ducky One2TKL",
        "Ducky One2Pro",
        "Ducky One-2 RGB",
        "Ducky/One2/Mini",
        "Ducky One 2 Pro Mini",
        "Ducky One 2 Horizon",
        "Ducky One 2 Skyline",
        "Ducky One 2 Tuxedo",
        "Ducky One 2 Pure White",
        "Ducky One 2 RIFICI",
        "Ducky Mecha Mini",
        "Ducky Mecha SF",
        "HyperX x Ducky One 2 Mini",
        "Ducky One 3 Daybreak",
        "DUCKY_ONE-3_SF",
        "DuckyOne2",
        "DKON1887",
        "DKON1887S",
        "DKON1808ST",
        "DKON1787ST",
        "DKON1861ST",
        "DKON1967ST",
        "DKON2061ST",
        "DKON2067ST"
    ])
    func matchesAllDuckyOneNamingVariants(name: String) {
        let device = HIDKeyboardDevice(
            productName: name,
            vendorID: 0x04D9,
            productID: 0x9999,
            locationID: 1,
            transport: "USB"
        )
        #expect(matcher.evaluate(device) == .duckyOneProductName)
        #expect(matcher.isMatch(device))
    }

    @Test("Matches Ducky One 2 TKL DKON1887 across Holtek, Nuvoton, and DuckyChannel generic USB-HID descriptors")
    func matchesDKON1887AcrossAllRealWorldUSBDescriptors() {
        let dkon1887KnownPID = HIDKeyboardDevice(
            productName: "USB-HID Keyboard",
            manufacturer: nil,
            vendorID: 0x04D9,
            productID: 0x0209,
            locationID: 100,
            transport: "USB"
        )
        let dkon1887UnlistedHoltekPID = HIDKeyboardDevice(
            productName: "USB-HID Keyboard",
            manufacturer: "Holtek Semiconductor, Inc.",
            vendorID: 0x04D9,
            productID: 0x4321,
            locationID: 101,
            transport: "USB"
        )
        let dkon1887HoltekFullProduct = HIDKeyboardDevice(
            productName: "Holtek Semiconductor, Inc. USB-HID Keyboard",
            manufacturer: nil,
            vendorID: 0x04D9,
            productID: 0x4322,
            locationID: 102,
            transport: "USB"
        )
        let dkon1887DuckyTKLName = HIDKeyboardDevice(
            productName: "Ducky TKL",
            manufacturer: "Ducky",
            vendorID: 0x04D9,
            productID: 0x4323,
            locationID: 103,
            transport: "USB"
        )
        let dkon1887DuckyChannelUnlistedPID = HIDKeyboardDevice(
            productName: "USB-HID Keyboard",
            manufacturer: nil,
            vendorID: 0x3233,
            productID: 0x8299,
            locationID: 104,
            transport: "USB"
        )
        let dkon1887NuvotonGeneric = HIDKeyboardDevice(
            productName: "USB-HID Keyboard",
            manufacturer: "Nuvoton",
            vendorID: 0x0416,
            productID: 0x0999,
            locationID: 105,
            transport: "USB"
        )

        #expect(matcher.evaluate(dkon1887KnownPID) == .knownDuckyOneUSBID)
        #expect(matcher.evaluate(dkon1887UnlistedHoltekPID) == .holtekNuvotonUSBKeyboard)
        #expect(matcher.evaluate(dkon1887HoltekFullProduct) == .holtekNuvotonUSBKeyboard)
        #expect(matcher.evaluate(dkon1887DuckyTKLName) == .genericDuckyUSBKeyboard)
        #expect(matcher.evaluate(dkon1887DuckyChannelUnlistedPID) == .knownDuckyVendorID)
        #expect(matcher.evaluate(dkon1887NuvotonGeneric) == .holtekNuvotonUSBKeyboard)
    }

    @Test("Rejects non-Ducky Holtek keyboards like Filco, Das Keyboard, and Varmilo")
    func rejectsOtherBrandsOnHoltekVendorID() {
        let filco = HIDKeyboardDevice(
            productName: "Filco Majestouch 2",
            manufacturer: "Diatec",
            vendorID: 0x04D9,
            productID: 0x4321,
            locationID: 200,
            transport: "USB"
        )
        let dasKeyboard = HIDKeyboardDevice(
            productName: "Das Keyboard 4",
            manufacturer: "Metadot",
            vendorID: 0x04D9,
            productID: 0x4322,
            locationID: 201,
            transport: "USB"
        )
        let varmilo = HIDKeyboardDevice(
            productName: "Varmilo VA87M",
            manufacturer: nil,
            vendorID: 0x04D9,
            productID: 0x4323,
            locationID: 202,
            transport: "USB"
        )

        #expect(matcher.evaluate(filco) == .notDuckyDevice)
        #expect(matcher.evaluate(dasKeyboard) == .notDuckyDevice)
        #expect(matcher.evaluate(varmilo) == .notDuckyDevice)
    }

    @Test("Enriches USB keyboards from IOKit IOUSBHostDevice descriptors and parses lossy NDJSON fields")
    func iousbEnrichmentAndLossyNDJSONParsing() throws {
        // Unexpected optional field type (`IOClass` as int) and hex LocationID must not drop the keyboard record.
        let lossyNDJSON = """
        {"Product":"USB-HID Keyboard","VendorID":1241,"ProductID":17185,"LocationID":"0x142000","Transport":"USB","PrimaryUsagePage":1,"PrimaryUsage":6,"IORegistryEntryID":4295009999,"IOClass":123,"type":"service"}
        """
        let records = HIDUtilBackend.parseNDJSON(lossyNDJSON)
        #expect(records.count == 1)
        let grouped = HIDKeyboardDevice.groupFromServices(records)
        #expect(grouped.count == 1)
        let kb = try #require(grouped.first)
        #expect(kb.locationID == 0x142000)

        let descriptors = [
            IOUSBDeviceDescriptor(
                vendorID: 0x04D9,
                productID: 0x4321,
                locationID: 0x142000,
                productName: "Ducky One 2 TKL",
                vendorName: "DuckyChannel International Co., Ltd."
            )
        ]
        let enriched = IOUSBMetadataReader.enrichKeyboards(grouped, with: descriptors)
        let enrichedKB = try #require(enriched.first)
        #expect(enrichedKB.productName == "Ducky One 2 TKL")
        #expect(enrichedKB.manufacturer == "DuckyChannel International Co., Ltd.")
        #expect(matcher.evaluate(enrichedKB) == .duckyOneProductName)
    }

    @Test("Matches Holtek, Nuvoton, and DuckyChannel One 2 keyboards reporting generic Ducky Keyboard product name")
    func matchesAllOne2HardwareIDsAndGenericDuckyDescriptors() {
        let one2RGBFull = HIDKeyboardDevice(
            productName: "Ducky Keyboard",
            manufacturer: "DuckyChannel International Co., Ltd.",
            vendorID: 0x04D9,
            productID: 0x0348,
            locationID: 10,
            transport: "USB"
        )
        let one2RGBTKL = HIDKeyboardDevice(
            productName: "Ducky Keyboard",
            manufacturer: "DuckyChannel International Co., Ltd.",
            vendorID: 0x04D9,
            productID: 0x0356,
            locationID: 11,
            transport: "USB"
        )
        let one2TKLBacklit = HIDKeyboardDevice(
            productName: "Ducky Keyboard",
            manufacturer: "DuckyChannel International Co., Ltd.",
            vendorID: 0x04D9,
            productID: 0x0296,
            locationID: 12,
            transport: "USB"
        )
        let one2SFChannelVID = HIDKeyboardDevice(
            productName: "USB Keyboard",
            manufacturer: "Ducky",
            vendorID: 0x3233,
            productID: 0x5311,
            locationID: 13,
            transport: "USB"
        )
        let one2MiniV2 = HIDKeyboardDevice(
            productName: "USB Keyboard",
            manufacturer: "Ducky",
            vendorID: 0x3233,
            productID: 0x6301,
            locationID: 14,
            transport: "USB"
        )
        let unlistedRegionalOne2 = HIDKeyboardDevice(
            productName: "Ducky Keyboard",
            manufacturer: "DuckyChannel International Co., Ltd.",
            vendorID: 0x04D9,
            productID: 0x0399,
            locationID: 15,
            transport: "USB"
        )

        #expect(matcher.evaluate(one2RGBFull) == .knownDuckyOneUSBID)
        #expect(matcher.evaluate(one2RGBTKL) == .knownDuckyOneUSBID)
        #expect(matcher.evaluate(one2TKLBacklit) == .knownDuckyOneUSBID)
        #expect(matcher.evaluate(one2SFChannelVID) == .knownDuckyOneUSBID)
        #expect(matcher.evaluate(one2MiniV2) == .knownDuckyOneUSBID)
        #expect(matcher.evaluate(unlistedRegionalOne2) == .genericDuckyUSBKeyboard)
    }

    @Test("Matches One 2 product names when Ducky is only in Manufacturer or omitted on a Ducky MCU VID")
    func matchesWhenBrandIsOnlyInManufacturerOrDuckyMCU() {
        let productWithoutBrand = HIDKeyboardDevice(
            productName: "One 2 RGB",
            manufacturer: "Ducky",
            vendorID: 0x04D9,
            productID: 0x9999,
            locationID: 20,
            transport: "USB"
        )
        let customOne2Variant = HIDKeyboardDevice(
            productName: "One 2 RIFICI",
            manufacturer: "Ducky",
            vendorID: 0x04D9,
            productID: 0x9998,
            locationID: 21,
            transport: "USB"
        )
        let noManufacturerHoltekOne2 = HIDKeyboardDevice(
            productName: "One 2 TKL",
            manufacturer: nil,
            vendorID: 0x04D9,
            productID: 0x9997,
            locationID: 22,
            transport: "USB"
        )

        #expect(matcher.evaluate(productWithoutBrand) == .duckyOneProductName)
        #expect(matcher.evaluate(customOne2Variant) == .duckyOneProductName)
        #expect(matcher.evaluate(noManufacturerHoltekOne2) == .duckyOneProductName)
    }

    @Test("Supports Ducky One 2 with macOS VID/PID override while strictly rejecting real USB Apple keyboards")
    func handlesMacOSVIDOverrideWithoutFalsePositivesOnAppleUSB() {
        let overriddenDucky = HIDKeyboardDevice(
            productName: "Ducky One2 SF RGB",
            manufacturer: "Ducky",
            vendorID: 0x05AC,
            productID: 0x0267,
            locationID: 30,
            transport: "USB"
        )
        let realAppleUSBKeyboard = HIDKeyboardDevice(
            productName: "Magic Keyboard with Touch ID",
            manufacturer: "Apple Inc.",
            vendorID: 0x05AC,
            productID: 0x0267,
            locationID: 31,
            transport: "USB"
        )
        let unrelatedHoltekKeyboard = HIDKeyboardDevice(
            productName: "Filco Majestouch 2",
            manufacturer: "Diatec",
            vendorID: 0x04D9,
            productID: 0x1234,
            locationID: 32,
            transport: "USB"
        )

        #expect(matcher.evaluate(overriddenDucky) == .duckyOneProductName)
        #expect(matcher.evaluate(realAppleUSBKeyboard) == .notDuckyDevice)
        #expect(!matcher.isMatch(realAppleUSBKeyboard, matchAnyDucky: true))
        #expect(matcher.evaluate(unrelatedHoltekKeyboard) == .notDuckyDevice)
        #expect(!matcher.isMatch(unrelatedHoltekKeyboard, matchAnyDucky: true))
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

    @Test("Match-any-Ducky setting toggles support for non-One USB Ducky models even on shared Holtek PIDs")
    func matchAnyDuckyToggleControlsNonOneModels() {
        let shine7 = HIDKeyboardDevice(
            productName: "Ducky Shine 7",
            vendorID: 0x04D9,
            productID: 0x0299,
            locationID: 42,
            transport: "USB"
        )
        let shine7SharedPID = HIDKeyboardDevice(
            productName: "Ducky Shine 7",
            manufacturer: "DuckyChannel International Co., Ltd.",
            vendorID: 0x04D9,
            productID: 0x0348,
            locationID: 43,
            transport: "USB"
        )

        #expect(matcher.evaluate(shine7, matchAnyDucky: false) == .notDuckyDevice)
        #expect(!matcher.isMatch(shine7, matchAnyDucky: false))
        #expect(matcher.evaluate(shine7SharedPID, matchAnyDucky: false) == .notDuckyDevice)

        #expect(matcher.evaluate(shine7, matchAnyDucky: true) == .anyDuckyProductName)
        #expect(matcher.isMatch(shine7, matchAnyDucky: true))
        #expect(matcher.evaluate(shine7SharedPID, matchAnyDucky: true) == .anyDuckyProductName)
    }

    @Test("Parses real hidutil NDJSON, harvests Manufacturer from device rows, and deduplicates only service interfaces")
    func ndjsonParsingAndPhysicalDeviceGrouping() throws {
        let sampleNDJSON = """
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":1,"PrimaryUsagePage":12,"IORegistryEntryID":4295003852,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":2,"PrimaryUsagePage":1,"IORegistryEntryID":4295003870,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":6,"PrimaryUsagePage":1,"IORegistryEntryID":4295003856,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"Product":"Ducky One2 SF RGB","VendorID":1046,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":6,"PrimaryUsagePage":1,"IORegistryEntryID":4295003862,"Transport":"USB","LocationID":1249568,"ProductID":291}
        {"IOClass":"AppleUserHIDDevice","VendorID":1046,"Product":"Ducky One2 SF RGB","type":"device","PrimaryUsage":6,"LocationID":1249568,"IORegistryEntryID":4295003801,"ProductID":291,"Transport":"USB","Manufacturer":"Ducky","PrimaryUsagePage":1,"IOUserClass":"AppleUserUSBHostHIDDevice"}
        {"IOClass":"AppleUserHIDDevice","VendorID":1046,"Product":"Ducky One2 SF RGB","type":"device","PrimaryUsage":6,"LocationID":1249568,"IORegistryEntryID":4295003809,"ProductID":291,"Transport":"USB","Manufacturer":"Ducky","PrimaryUsagePage":1,"IOUserClass":"AppleUserUSBHostHIDDevice"}
        {"Product":"USB Keyboard","VendorID":1241,"IOUserClass":"AppleUserHIDEventDriver","IOClass":"AppleUserHIDEventService","type":"service","PrimaryUsage":6,"PrimaryUsagePage":1,"IORegistryEntryID":4295003900,"Transport":"USB","LocationID":1249999,"ProductID":840}
        {"IOClass":"AppleUserHIDDevice","VendorID":1241,"Product":"Ducky Keyboard","type":"device","PrimaryUsage":6,"LocationID":1249999,"IORegistryEntryID":4295003901,"ProductID":840,"Transport":"USB","Manufacturer":"DuckyChannel International Co., Ltd.","PrimaryUsagePage":1,"IOUserClass":"AppleUserUSBHostHIDDevice"}
        {"Product":"Houman’s Magic Keyboard","VendorID":76,"IOClass":"AppleHIDKeyboardEventDriverV2","type":"service","PrimaryUsage":6,"PrimaryUsagePage":1,"IORegistryEntryID":4295003793,"Transport":"Bluetooth","LocationID":2063839060,"ProductID":802}
        """

        let records = HIDUtilBackend.parseNDJSON(sampleNDJSON)
        #expect(records.count == 9)

        let keyboards = HIDKeyboardDevice.groupFromServices(records)
        #expect(keyboards.count == 3)

        let ducky = try #require(keyboards.first { $0.productName == "Ducky One2 SF RGB" })
        #expect(ducky.vendorID == 0x0416)
        #expect(ducky.productID == 0x0123)
        #expect(ducky.manufacturer == "Ducky")
        // Must contain ONLY the 2 `service` registry IDs (6KRO + NKRO), NOT the `device` IDs
        #expect(ducky.serviceRegistryIDs == [4295003856, 4295003862])
        #expect(matcher.isMatch(ducky))

        let duckyRGB = try #require(keyboards.first { $0.vendorID == 0x04D9 && $0.productID == 0x0348 })
        #expect(duckyRGB.productName == "Ducky Keyboard")
        #expect(duckyRGB.manufacturer == "DuckyChannel International Co., Ltd.")
        #expect(duckyRGB.serviceRegistryIDs == [4295003900])
        #expect(matcher.evaluate(duckyRGB) == .knownDuckyOneUSBID)

        let magic = try #require(keyboards.first { $0.productName.contains("Magic Keyboard") })
        #expect(!matcher.isMatch(magic))
    }
}
