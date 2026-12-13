import Foundation

/// Raw service or device record decoded from `hidutil list --ndjson`.
public struct HIDServiceRecord: Codable, Equatable, Sendable {
    public let product: String?
    public let manufacturer: String?
    public let vendorID: Int?
    public let productID: Int?
    public let locationID: Int?
    public let transport: String?
    public let primaryUsagePage: Int?
    public let primaryUsage: Int?
    public let registryEntryID: UInt64?
    public let ioClass: String?
    public let ioUserClass: String?
    public let type: String?

    enum CodingKeys: String, CodingKey {
        case product = "Product"
        case manufacturer = "Manufacturer"
        case vendorID = "VendorID"
        case productID = "ProductID"
        case locationID = "LocationID"
        case transport = "Transport"
        case primaryUsagePage = "PrimaryUsagePage"
        case primaryUsage = "PrimaryUsage"
        case registryEntryID = "IORegistryEntryID"
        case ioClass = "IOClass"
        case ioUserClass = "IOUserClass"
        case type
    }

    public init(
        product: String?,
        manufacturer: String? = nil,
        vendorID: Int?,
        productID: Int?,
        locationID: Int?,
        transport: String?,
        primaryUsagePage: Int?,
        primaryUsage: Int?,
        registryEntryID: UInt64? = nil,
        ioClass: String? = nil,
        ioUserClass: String? = nil,
        type: String? = "service"
    ) {
        self.product = product
        self.manufacturer = manufacturer
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.transport = transport
        self.primaryUsagePage = primaryUsagePage
        self.primaryUsage = primaryUsage
        self.registryEntryID = registryEntryID
        self.ioClass = ioClass
        self.ioUserClass = ioUserClass
        self.type = type
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.product = Self.decodeLossyString(container, forKey: .product)
        self.manufacturer = Self.decodeLossyString(container, forKey: .manufacturer)
        self.vendorID = Self.decodeLossyInt(container, forKey: .vendorID)
        self.productID = Self.decodeLossyInt(container, forKey: .productID)
        self.locationID = Self.decodeLossyInt(container, forKey: .locationID)
        self.transport = Self.decodeLossyString(container, forKey: .transport)
        self.primaryUsagePage = Self.decodeLossyInt(container, forKey: .primaryUsagePage)
        self.primaryUsage = Self.decodeLossyInt(container, forKey: .primaryUsage)
        self.registryEntryID = Self.decodeLossyUInt64(container, forKey: .registryEntryID)
        self.ioClass = Self.decodeLossyString(container, forKey: .ioClass)
        self.ioUserClass = Self.decodeLossyString(container, forKey: .ioUserClass)
        self.type = Self.decodeLossyString(container, forKey: .type)
    }

    private static func decodeLossyString(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> String? {
        if let str = try? container.decodeIfPresent(String.self, forKey: key) {
            return str
        }
        return nil
    }

    private static func decodeLossyInt(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> Int? {
        if let intVal = try? container.decodeIfPresent(Int.self, forKey: key) {
            return intVal
        }
        if let uintVal = try? container.decodeIfPresent(UInt64.self, forKey: key),
           uintVal <= UInt64(Int.max) {
            return Int(uintVal)
        }
        if let strVal = try? container.decodeIfPresent(String.self, forKey: key) {
            let trimmed = strVal.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("0x") {
                return Int(trimmed.dropFirst(2), radix: 16)
            }
            return Int(trimmed)
        }
        return nil
    }

    private static func decodeLossyUInt64(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> UInt64? {
        if let uintVal = try? container.decodeIfPresent(UInt64.self, forKey: key) {
            return uintVal
        }
        if let intVal = try? container.decodeIfPresent(Int.self, forKey: key), intVal >= 0 {
            return UInt64(intVal)
        }
        if let strVal = try? container.decodeIfPresent(String.self, forKey: key) {
            let trimmed = strVal.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("0x") {
                return UInt64(trimmed.dropFirst(2), radix: 16)
            }
            return UInt64(trimmed)
        }
        return nil
    }

    /// True when this record represents a HID Keyboard (`UsagePage = 1`, `Usage = 6`).
    public var isKeyboardService: Bool {
        primaryUsagePage == 1 && primaryUsage == 6
    }

    /// True when this record is an `IOHIDEventService` targetable by `hidutil property --set`.
    /// Records without an explicit `type` are treated as services for backward compatibility.
    public var isEventService: Bool {
        guard let type else { return true }
        return type.caseInsensitiveCompare("service") == .orderedSame
    }

    /// True when the transport is USB.
    public var isUSB: Bool {
        guard let transport else { return false }
        let lower = transport.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower == "usb" || lower.hasPrefix("usb")
    }
}

/// A physical keyboard device grouped from one or more underlying HID keyboard services
/// (e.g. Ducky keyboards expose both a 6KRO and NKRO keyboard interface on the same `LocationID`).
public struct HIDKeyboardDevice: Equatable, Hashable, Sendable, Identifiable {
    public let productName: String
    public let manufacturer: String?
    public let vendorID: Int
    public let productID: Int
    public let locationID: Int?
    public let transport: String
    public let serviceRegistryIDs: [UInt64]

    public var id: String {
        let locPart = locationID.map { String($0) } ?? "none"
        return "\(vendorID):\(productID):\(locPart):\(transport.lowercased())"
    }

    public var isUSB: Bool {
        let lower = transport.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower == "usb" || lower.hasPrefix("usb")
    }

    public var vendorIDHex: String {
        String(format: "0x%04X", vendorID)
    }

    public var productIDHex: String {
        String(format: "0x%04X", productID)
    }

    public var locationIDHex: String? {
        locationID.map { String(format: "0x%X", $0) }
    }

    public var hardwareIdentifier: String {
        "\(vendorIDHex):\(productIDHex)"
    }

    public init(
        productName: String,
        manufacturer: String? = nil,
        vendorID: Int,
        productID: Int,
        locationID: Int?,
        transport: String,
        serviceRegistryIDs: [UInt64] = []
    ) {
        self.productName = productName
        self.manufacturer = manufacturer
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.transport = transport
        self.serviceRegistryIDs = serviceRegistryIDs.sorted()
    }

    /// Builds the exact JSON matching dictionary targeting ONLY this physical keyboard's HID keyboard services.
    public func hidUtilMatchingDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "VendorID": vendorID,
            "ProductID": productID,
            "Transport": transport,
            "PrimaryUsagePage": 1,
            "PrimaryUsage": 6
        ]
        if let locationID {
            dict["LocationID"] = locationID
        }
        return dict
    }

    /// Groups raw `HIDServiceRecord` rows into unique physical keyboards.
    /// Harvests `Manufacturer` and best `Product` strings from companion `type == "device"` rows while
    /// keeping `serviceRegistryIDs` strictly scoped to `type == "service"` `IOHIDEventService` entries.
    public static func groupFromServices(_ records: [HIDServiceRecord]) -> [HIDKeyboardDevice] {
        struct GroupKey: Hashable {
            let vendorID: Int
            let productID: Int
            let locationID: Int?
            let transportLowercased: String
        }

        struct FallbackKey: Hashable {
            let vendorID: Int
            let productID: Int
            let transportLowercased: String
        }

        struct Metadata {
            var productName: String?
            var manufacturer: String?
        }

        let keyboardRecords = records.filter(\.isKeyboardService)

        // Pass 1: Harvest Product and Manufacturer metadata from all keyboard records (both "device" and "service").
        var metadataByGroup: [GroupKey: Metadata] = [:]
        var metadataByHardware: [FallbackKey: Metadata] = [:]

        for record in keyboardRecords {
            guard let vendorID = record.vendorID,
                  let productID = record.productID else {
                continue
            }

            let transport = record.transport ?? "Unknown"
            let transportLower = transport.lowercased()
            let key = GroupKey(
                vendorID: vendorID,
                productID: productID,
                locationID: record.locationID,
                transportLowercased: transportLower
            )
            let fallbackKey = FallbackKey(
                vendorID: vendorID,
                productID: productID,
                transportLowercased: transportLower
            )

            let cleanProduct = cleanedNonEmpty(record.product)
            let cleanManufacturer = cleanedNonEmpty(record.manufacturer)

            var groupMeta = metadataByGroup[key] ?? Metadata()
            if let cleanProduct, shouldPreferProductName(cleanProduct, over: groupMeta.productName) {
                groupMeta.productName = cleanProduct
            }
            if let cleanManufacturer, groupMeta.manufacturer == nil {
                groupMeta.manufacturer = cleanManufacturer
            }
            metadataByGroup[key] = groupMeta

            var hwMeta = metadataByHardware[fallbackKey] ?? Metadata()
            if let cleanProduct, shouldPreferProductName(cleanProduct, over: hwMeta.productName) {
                hwMeta.productName = cleanProduct
            }
            if let cleanManufacturer, hwMeta.manufacturer == nil {
                hwMeta.manufacturer = cleanManufacturer
            }
            metadataByHardware[fallbackKey] = hwMeta
        }

        // Pass 2: Group targetable HID event services (`type == "service"` or omitted).
        // If input contains only `device` records (no services), fall back to them gracefully.
        let serviceRecords = keyboardRecords.filter(\.isEventService)
        let recordsToGroup = serviceRecords.isEmpty ? keyboardRecords : serviceRecords

        var grouped: [GroupKey: (name: String, manufacturer: String?, transport: String, registryIDs: Set<UInt64>)] = [:]

        for record in recordsToGroup {
            guard let vendorID = record.vendorID,
                  let productID = record.productID else {
                continue
            }

            let transport = record.transport ?? "Unknown"
            let transportLower = transport.lowercased()
            let key = GroupKey(
                vendorID: vendorID,
                productID: productID,
                locationID: record.locationID,
                transportLowercased: transportLower
            )
            let fallbackKey = FallbackKey(
                vendorID: vendorID,
                productID: productID,
                transportLowercased: transportLower
            )

            let meta = metadataByGroup[key]
            let hwMeta = metadataByHardware[fallbackKey]
            var resolvedProduct: String? = nil
            for candidate in [cleanedNonEmpty(record.product), meta?.productName, hwMeta?.productName].compactMap({ $0 }) {
                if shouldPreferProductName(candidate, over: resolvedProduct) {
                    resolvedProduct = candidate
                }
            }
            let displayName = resolvedProduct
                ?? "USB Keyboard (\(String(format: "0x%04X:0x%04X", vendorID, productID)))"
            let resolvedManufacturer = cleanedNonEmpty(record.manufacturer)
                ?? meta?.manufacturer
                ?? hwMeta?.manufacturer

            var entry = grouped[key] ?? (
                name: displayName,
                manufacturer: resolvedManufacturer,
                transport: transport,
                registryIDs: []
            )
            if shouldPreferProductName(displayName, over: entry.name) {
                entry.name = displayName
            }
            if entry.manufacturer == nil, let resolvedManufacturer {
                entry.manufacturer = resolvedManufacturer
            }
            if let regID = record.registryEntryID {
                entry.registryIDs.insert(regID)
            }
            grouped[key] = entry
        }

        return grouped.map { key, value in
            HIDKeyboardDevice(
                productName: value.name,
                manufacturer: value.manufacturer,
                vendorID: key.vendorID,
                productID: key.productID,
                locationID: key.locationID,
                transport: value.transport,
                serviceRegistryIDs: Array(value.registryIDs)
            )
        }
        .sorted { lhs, rhs in
            if lhs.productName != rhs.productName {
                return lhs.productName.localizedCaseInsensitiveCompare(rhs.productName) == .orderedAscending
            }
            return lhs.id < rhs.id
        }
    }

    private static func cleanedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func shouldPreferProductName(_ candidate: String, over existing: String?) -> Bool {
        guard let existing else { return true }
        let existingGeneric = isPlaceholderProductName(existing)
        let candidateGeneric = isPlaceholderProductName(candidate)
        if existingGeneric && !candidateGeneric {
            return true
        }
        return false
    }

    static func isPlaceholderProductName(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.isEmpty
            || lower == "usb keyboard"
            || lower == "usb-hid keyboard"
            || lower == "usb hid keyboard"
            || lower == "keyboard"
            || lower == "hid keyboard"
            || lower == "usb composite device"
            || lower.hasPrefix("usb keyboard (0x")
    }
}

public enum DuckyMatchReason: Equatable, Sendable {
    case duckyOneProductName
    case knownDuckyOneUSBID
    case genericDuckyUSBKeyboard
    case holtekNuvotonUSBKeyboard
    case customApprovedUSBID
    case anyDuckyProductName
    case knownDuckyVendorID
    case notUSB(transport: String)
    case notDuckyDevice

    public var isMatch: Bool {
        switch self {
        case .duckyOneProductName,
             .knownDuckyOneUSBID,
             .genericDuckyUSBKeyboard,
             .holtekNuvotonUSBKeyboard,
             .customApprovedUSBID,
             .anyDuckyProductName,
             .knownDuckyVendorID:
            return true
        case .notUSB, .notDuckyDevice:
            return false
        }
    }

    public var description: String {
        switch self {
        case .duckyOneProductName:
            return "Matched Ducky One series (USB)"
        case .knownDuckyOneUSBID:
            return "Matched known Ducky One USB ID"
        case .genericDuckyUSBKeyboard:
            return "Matched Ducky USB keyboard descriptor"
        case .holtekNuvotonUSBKeyboard:
            return "Matched Holtek/Nuvoton Ducky One 2 USB keyboard"
        case .customApprovedUSBID:
            return "Matched user-approved USB keyboard"
        case .anyDuckyProductName:
            return "Matched Ducky USB keyboard"
        case .knownDuckyVendorID:
            return "Matched DuckyChannel USB Vendor ID"
        case .notUSB(let transport):
            return "Ignored (\(transport), not USB)"
        case .notDuckyDevice:
            return "Ignored (not a Ducky One keyboard)"
        }
    }
}

/// Identifies Ducky One (including all One 2 variants such as DKON1887 TKL, and optionally any Ducky)
/// keyboards connected over USB.
public struct DuckyDeviceMatcher: Sendable {
    /// USB Vendor IDs used by Ducky keyboards.
    public enum KnownVendorID {
        /// Nuvoton / Winbond Technology Corp. (used on Ducky One 2 SF RGB and related boards)
        public static let nuvoton = 0x0416
        /// Holtek Semiconductor, Inc. (used on Ducky One, One 2 TKL DKON1887, One 2 Full DKON1808, RGB, Mini, Backlit)
        public static let holtek = 0x04D9
        /// DuckyChannel International Co., Ltd. (used on Ducky One 2 v2 Mini/SF/TKL, One 2 Pro, One 3, Origin, One X)
        public static let duckyChannel = 0x3233
    }

    /// Known `(VendorID, ProductID)` pairs specifically belonging to Ducky One series keyboards,
    /// used as a fallback if a keyboard reports a generic/empty product string (e.g. `"Ducky Keyboard"` or `"USB-HID Keyboard"`).
    public static let knownDuckyOneHardwareIDs: Set<HardwareIDPair> = [
        // Ducky One 2 SF / Mini RGB (Nuvoton VID 0x0416)
        HardwareIDPair(vendorID: KnownVendorID.nuvoton, productID: 0x0123), // Ducky One 2 SF RGB / One 2 Mini (Nuvoton)

        // Ducky One / One 2 Full-size (DKON1808), TKL (DKON1887/DKON1787), RGB, Mini (DKON1861),
        // Horizon, Skyline, Tuxedo, Midnight, Backlit (Holtek VID 0x04D9)
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0143), // Ducky One
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0159), // Ducky One / One 2 Single-Backlit
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0167), // Ducky One TKL
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0169), // Ducky One / One 2 TKL variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0170), // Ducky One / One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0171), // Ducky One / One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0188), // Ducky One / One 2 Full-size
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0189), // Ducky One / One 2 TKL variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0192), // Ducky One / One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0201), // Ducky One / One 2 RGB
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0209), // Ducky One 2 / TKL (Holtek)
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0221), // Ducky One / One 2 RGB TKL
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0228), // Ducky One 2 TKL / Full variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0229), // Ducky One 2 (Horizon/Skyline/Tuxedo)
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0232), // Ducky One 2 TKL variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0255), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0256), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0296), // Ducky One 2 TKL (DKON1887) / Full-size
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0297), // Ducky One 2 TKL (DKON1887) variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0348), // Ducky One 2 RGB Full / One 2 Mini v1
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0349), // Ducky One 2 RGB variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0354), // Ducky One 2 TKL variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0355), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0356), // Ducky One 2 RGB TKL / One 2 Mini (2020)
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0357), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0358), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0359), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0366), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0367), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0374), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0375), // Ducky One 2 variant
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0xA096), // Ducky One 2 Holtek variant

        // Ducky One 2 v2 / One 2 Pro / Mecha / One 3 series (DuckyChannel VID 0x3233)
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x1011), // Ducky One 3 RGB / One 2 Pro Full
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x1301), // Ducky One 2 / One 3 Full
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x1311), // Ducky One 3 RGB Full / One 2 Pro RGB
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x5301), // Ducky One 2 SF
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x5311), // Ducky One 2 SF RGB
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6301), // Ducky One 2 Mini RGB v2 (DKON2061ST)
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6302), // Ducky One 2 Mini / Mecha Mini
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6311), // Ducky One 3 Mini / SF / One 2 Pro Mini
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6321), // Ducky One 3 TKL
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6331), // Ducky One 3 Full
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x8301), // Ducky One 2 / One 3 TKL
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x8311)  // Ducky One 3 TKL RGB / One 2 Pro TKL
    ]

    /// Known Ducky MCU vendor IDs (Holtek, Nuvoton, DuckyChannel).
    private static let knownDuckyMCUVendorIDs: Set<Int> = [
        KnownVendorID.nuvoton,
        KnownVendorID.holtek,
        KnownVendorID.duckyChannel
    ]

    /// Explicit non-One Ducky keyboard series names so `matchAnyDucky == false` does not falsely match them
    /// even if they share a Holtek PID (e.g., Shine 7 sharing `0x04D9:0x0348`).
    private static let explicitNonOneSeriesTokens: Set<String> = [
        "shine", "miya", "zero", "premier", "legend", "origin", "pocket"
    ]

    public struct HardwareIDPair: Codable, Hashable, Sendable, Identifiable {
        public let vendorID: Int
        public let productID: Int

        public var id: String {
            String(format: "0x%04X:0x%04X", vendorID, productID)
        }

        public init(vendorID: Int, productID: Int) {
            self.vendorID = vendorID
            self.productID = productID
        }
    }

    public init() {}

    /// Evaluates whether a keyboard matches the USB Ducky One criteria (or a user-approved USB hardware ID).
    public func evaluate(
        _ device: HIDKeyboardDevice,
        matchAnyDucky: Bool = false,
        customHardwareIDs: Set<HardwareIDPair> = []
    ) -> DuckyMatchReason {
        guard device.isUSB else {
            return .notUSB(transport: device.transport)
        }

        let idPair = HardwareIDPair(vendorID: device.vendorID, productID: device.productID)
        if customHardwareIDs.contains(idPair) {
            return .customApprovedUSBID
        }

        let normalizedProduct = Self.normalizeProductName(device.productName)
        let normalizedManufacturer = device.manufacturer.map(Self.normalizeProductName) ?? ""
        let isDuckyBrand = normalizedProduct.contains("ducky")
            || normalizedManufacturer.contains("ducky")
            || device.vendorID == KnownVendorID.duckyChannel

        // 1) Explicit Ducky One / One 2 / One 3 / Mecha Mini & SF / DKON model name match.
        //    Works even if "Ducky" is only in Manufacturer or if VID/PID was overridden (e.g. macOS 0x05AC override).
        if Self.matchesDuckyOneName(
            normalizedProduct,
            normalizedManufacturer: normalizedManufacturer,
            vendorID: device.vendorID
        ) {
            return .duckyOneProductName
        }

        // Respect explicit non-One Ducky models (e.g., "Ducky Shine 7", "Ducky Miya Pro") when matchAnyDucky is OFF.
        let isExplicitNonOne = Self.isExplicitNonOneDuckySeries(normalizedProduct)

        if !isExplicitNonOne {
            // 2) Known Ducky One / One 2 / One 3 USB VendorID + ProductID fallback (handles "Ducky Keyboard" / "USB-HID Keyboard").
            if Self.knownDuckyOneHardwareIDs.contains(idPair) {
                return .knownDuckyOneUSBID
            }

            // 3) DuckyChannel's own USB-IF Vendor ID (0x3233) is used exclusively by Ducky keyboards
            //    (One 2 v2 / SF / Mini / TKL / Pro / One 3 / One X).
            if device.vendorID == KnownVendorID.duckyChannel {
                return .knownDuckyVendorID
            }

            // 4) Generic or form-factor Ducky USB keyboard descriptor (e.g. "Ducky Keyboard", "Ducky TKL",
            //    "Ducky Mechanical Keyboard", or "USB-HID Keyboard" with Manufacturer = "Ducky" / "DuckyChannel...").
            if isDuckyBrand && Self.isGenericOrFormFactorDuckyProductName(normalizedProduct) {
                return .genericDuckyUSBKeyboard
            }

            // 5) Holtek (0x04D9) / Nuvoton (0x0416) unbranded generic USB-HID Keyboard fallback:
            //    Ducky One 2 non-backlit / TKL / Full-size boards (e.g. DKON1887, DKON1808) often ship with
            //    generic Holtek descriptors ("USB-HID Keyboard", empty or "Holtek" manufacturer) across
            //    multiple regional/revision PIDs. Reject any keyboard naming another brand (e.g. Filco/Diatec).
            if (device.vendorID == KnownVendorID.holtek || device.vendorID == KnownVendorID.nuvoton)
                && Self.isUnbrandedHoltekOrNuvotonKeyboard(
                    normalizedProduct: normalizedProduct,
                    normalizedManufacturer: normalizedManufacturer
                ) {
                return .holtekNuvotonUSBKeyboard
            }
        }

        // 6) Optional broad mode: match any USB Ducky keyboard regardless of model line.
        if matchAnyDucky {
            if normalizedProduct.contains("ducky") || normalizedManufacturer.contains("ducky") {
                return .anyDuckyProductName
            }
            if device.vendorID == KnownVendorID.duckyChannel {
                return .knownDuckyVendorID
            }
        }

        return .notDuckyDevice
    }

    public func isMatch(
        _ device: HIDKeyboardDevice,
        matchAnyDucky: Bool = false,
        customHardwareIDs: Set<HardwareIDPair> = []
    ) -> Bool {
        evaluate(device, matchAnyDucky: matchAnyDucky, customHardwareIDs: customHardwareIDs).isMatch
    }

    /// Normalizes punctuation/whitespace/casing to make product name matching resilient across firmware revisions.
    static func normalizeProductName(_ raw: String) -> String {
        let separators: Set<Character> = ["_", "-", "/", ".", "(", ")", "+", ",", ":"]
        let cleaned = String(raw.lowercased().map { separators.contains($0) ? " " : $0 })
        return cleaned
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func matchesDuckyOneName(
        _ normalizedProduct: String,
        normalizedManufacturer: String = "",
        vendorID: Int = 0
    ) -> Bool {
        // Handles "duckyone", "duckyone2", "duckyone2sf", "duckyone2rgb", "duckyone3", etc.
        if normalizedProduct.contains("duckyone") {
            return true
        }

        let tokens = normalizedProduct.split(separator: " ").map(String.init)
        let isDuckyBrand = normalizedProduct.contains("ducky")
            || normalizedManufacturer.contains("ducky")
            || vendorID == KnownVendorID.duckyChannel
        let isKnownMCU = knownDuckyMCUVendorIDs.contains(vendorID)

        // Handles Ducky One model numbers like DKON1887, DKON1808ST, DKON1787ST, DKON1861ST, DKON1967ST, DKON2061ST, DKON2067ST.
        let hasDKONCode = tokens.contains { token in
            token.hasPrefix("dkon") && token.count >= 6 && token.dropFirst(4).prefix(2).allSatisfy(\.isNumber)
        }
        if hasDKONCode {
            return true
        }

        // Handles "one", "one2", "one2rgb", "one2sf", "one2mini", "one2tkl", "one2pro", "one3", "one4".
        let hasExactOneToken = tokens.contains("one")
        let hasVersionedOneToken = tokens.contains { token in
            guard token.hasPrefix("one"), token.count >= 4 else { return false }
            let fourth = token[token.index(token.startIndex, offsetBy: 3)]
            return fourth >= "1" && fourth <= "9"
        }

        if isDuckyBrand && (hasExactOneToken || hasVersionedOneToken) {
            return true
        }

        // Even if "Ducky" is missing from both Product & Manufacturer on a known Ducky MCU VID,
        // "One 2 ..." / "One2 ..." / "One 3 ..." unambiguously identifies Ducky One 2 / One 3.
        if isKnownMCU {
            if hasVersionedOneToken {
                return true
            }
            if let oneIndex = tokens.firstIndex(of: "one"), oneIndex + 1 < tokens.count {
                let nextToken = tokens[oneIndex + 1]
                if nextToken == "2" || nextToken == "3" || nextToken == "4" || nextToken == "x" {
                    return true
                }
            }
        }

        // Ducky Mecha Mini & Mecha SF are aluminum-chassis One 2 Mini / One 2 SF keyboards.
        if isDuckyBrand && tokens.contains("mecha") && (tokens.contains("mini") || tokens.contains("sf") || tokens.contains("pro")) {
            return true
        }

        return false
    }

    static func isExplicitNonOneDuckySeries(_ normalizedProduct: String) -> Bool {
        let tokens = Set(normalizedProduct.split(separator: " ").map(String.init))
        return !tokens.isDisjoint(with: explicitNonOneSeriesTokens)
    }

    static func isGenericOrFormFactorDuckyProductName(_ normalizedProduct: String) -> Bool {
        if normalizedProduct.isEmpty {
            return true
        }
        // Fallback name generated by groupFromServices when Product was empty: "usb keyboard 0x04d9 0x0348"
        if normalizedProduct.hasPrefix("usb keyboard 0x") {
            return true
        }
        let allowedTokens: Set<String> = [
            "ducky", "duckychannel", "channel", "international", "co", "ltd",
            "usb", "hid", "keyboard", "kbd", "gaming", "mechanical", "wired", "device",
            "tkl", "mini", "sf", "full", "pro", "rgb", "led", "backlit", "non", "white", "black"
        ]
        let tokens = normalizedProduct.split(separator: " ").map(String.init)
        return !tokens.isEmpty && tokens.allSatisfy { allowedTokens.contains($0) }
    }

    static func isUnbrandedHoltekOrNuvotonKeyboard(
        normalizedProduct: String,
        normalizedManufacturer: String
    ) -> Bool {
        // Manufacturer must be empty/absent or explicitly Holtek/Nuvoton/Winbond/Ducky/Generic (never Filco/Diatec/Apple/etc.).
        let allowedManufacturerTokens: Set<String> = [
            "holtek", "semiconductor", "inc", "corp", "corporation", "co", "ltd",
            "nuvoton", "technology", "winbond", "electronics",
            "ducky", "duckychannel", "channel", "international",
            "usb", "hid", "generic", "standard", "unknown"
        ]
        if !normalizedManufacturer.isEmpty {
            let mfrTokens = normalizedManufacturer.split(separator: " ").map(String.init)
            guard mfrTokens.allSatisfy({ allowedManufacturerTokens.contains($0) }) else {
                return false
            }
        }

        if normalizedProduct.isEmpty || normalizedProduct.hasPrefix("usb keyboard 0x") {
            return true
        }

        let allowedProductTokens: Set<String> = [
            "holtek", "semiconductor", "inc", "corp", "corporation", "co", "ltd",
            "nuvoton", "technology", "winbond", "electronics",
            "usb", "hid", "keyboard", "kbd", "gaming", "mechanical", "wired", "composite", "device", "standard", "generic"
        ]
        let productTokens = normalizedProduct.split(separator: " ").map(String.init)
        return !productTokens.isEmpty && productTokens.allSatisfy { allowedProductTokens.contains($0) }
    }
}
