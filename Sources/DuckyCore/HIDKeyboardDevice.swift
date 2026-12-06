import Foundation

/// Raw service record decoded from `hidutil list --ndjson`.
public struct HIDServiceRecord: Codable, Equatable, Sendable {
    public let product: String?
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

    /// True when this service represents a HID Keyboard (`UsagePage = 1`, `Usage = 6`).
    public var isKeyboardService: Bool {
        primaryUsagePage == 1 && primaryUsage == 6
    }

    /// True when the transport is USB.
    public var isUSB: Bool {
        transport?.caseInsensitiveCompare("USB") == .orderedSame
    }
}

/// A physical keyboard device grouped from one or more underlying HID keyboard services
/// (e.g. Ducky keyboards expose both a 6KRO and NKRO keyboard interface on the same `LocationID`).
public struct HIDKeyboardDevice: Equatable, Hashable, Sendable, Identifiable {
    public let productName: String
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
        transport.caseInsensitiveCompare("USB") == .orderedSame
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
        vendorID: Int,
        productID: Int,
        locationID: Int?,
        transport: String,
        serviceRegistryIDs: [UInt64] = []
    ) {
        self.productName = productName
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
    public static func groupFromServices(_ records: [HIDServiceRecord]) -> [HIDKeyboardDevice] {
        struct GroupKey: Hashable {
            let vendorID: Int
            let productID: Int
            let locationID: Int?
            let transportLowercased: String
        }

        var grouped: [GroupKey: (name: String, transport: String, registryIDs: Set<UInt64>)] = [:]

        for record in records where record.isKeyboardService {
            guard let vendorID = record.vendorID,
                  let productID = record.productID else {
                continue
            }

            let transport = record.transport ?? "Unknown"
            let name = record.product?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (name?.isEmpty == false ? name! : "USB Keyboard (\(String(format: "0x%04X:0x%04X", vendorID, productID)))")
            let key = GroupKey(
                vendorID: vendorID,
                productID: productID,
                locationID: record.locationID,
                transportLowercased: transport.lowercased()
            )

            var entry = grouped[key] ?? (name: displayName, transport: transport, registryIDs: [])
            if let regID = record.registryEntryID {
                entry.registryIDs.insert(regID)
            }
            grouped[key] = entry
        }

        return grouped.map { key, value in
            HIDKeyboardDevice(
                productName: value.name,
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
}

public enum DuckyMatchReason: Equatable, Sendable {
    case duckyOneProductName
    case knownDuckyOneUSBID
    case anyDuckyProductName
    case knownDuckyVendorID
    case notUSB(transport: String)
    case notDuckyDevice

    public var isMatch: Bool {
        switch self {
        case .duckyOneProductName, .knownDuckyOneUSBID, .anyDuckyProductName, .knownDuckyVendorID:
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

/// Identifies Ducky One (and optionally any Ducky) keyboards connected over USB.
public struct DuckyDeviceMatcher: Sendable {
    /// USB Vendor IDs used by Ducky keyboards.
    public enum KnownVendorID {
        /// Nuvoton Technology Corp. (used on Ducky One 2 SF RGB and related boards)
        public static let nuvoton = 0x0416
        /// Holtek Semiconductor, Inc. (used on classic Ducky One, One 2 Mini/TKL/Full, Shine)
        public static let holtek = 0x04D9
        /// DuckyChannel International Co., Ltd. (used on Ducky One 3 / Origin / newer boards)
        public static let duckyChannel = 0x3233
    }

    /// Known `(VendorID, ProductID)` pairs specifically belonging to Ducky One series keyboards,
    /// used as a fallback if a keyboard reports a generic/empty product string.
    public static let knownDuckyOneHardwareIDs: Set<HardwareIDPair> = [
        // Ducky One 2 SF RGB (Nuvoton)
        HardwareIDPair(vendorID: KnownVendorID.nuvoton, productID: 0x0123),
        // Ducky One / One 2 / One 2 Mini / One 2 TKL (Holtek)
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0143), // Ducky One
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0167), // Ducky One TKL
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0201), // Ducky One 2 RGB
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0221), // Ducky One 2 RGB TKL
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0229), // Ducky One 2
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0348), // Ducky One 2 Mini RGB
        HardwareIDPair(vendorID: KnownVendorID.holtek, productID: 0x0356), // Ducky One 2 Mini (2020)
        // Ducky One 3 series (DuckyChannel VID 0x3233)
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6301), // One 3 Mini
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6311), // One 3 SF
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6321), // One 3 TKL
        HardwareIDPair(vendorID: KnownVendorID.duckyChannel, productID: 0x6331)  // One 3 Full
    ]

    public struct HardwareIDPair: Hashable, Sendable {
        public let vendorID: Int
        public let productID: Int
        public init(vendorID: Int, productID: Int) {
            self.vendorID = vendorID
            self.productID = productID
        }
    }

    public init() {}

    /// Evaluates whether a keyboard matches the USB Ducky One criteria.
    public func evaluate(_ device: HIDKeyboardDevice, matchAnyDucky: Bool = false) -> DuckyMatchReason {
        guard device.isUSB else {
            return .notUSB(transport: device.transport)
        }

        let normalized = Self.normalizeProductName(device.productName)

        // Matches "Ducky One", "DuckyOne", "Ducky One2 SF RGB", "Ducky One 2 Mini", "Ducky One 3 TKL", etc.
        if Self.matchesDuckyOneName(normalized) {
            return .duckyOneProductName
        }

        let idPair = HardwareIDPair(vendorID: device.vendorID, productID: device.productID)
        if Self.knownDuckyOneHardwareIDs.contains(idPair) {
            return .knownDuckyOneUSBID
        }

        if matchAnyDucky {
            if normalized.contains("ducky") {
                return .anyDuckyProductName
            }
            if device.vendorID == KnownVendorID.duckyChannel {
                return .knownDuckyVendorID
            }
        }

        return .notDuckyDevice
    }

    public func isMatch(_ device: HIDKeyboardDevice, matchAnyDucky: Bool = false) -> Bool {
        evaluate(device, matchAnyDucky: matchAnyDucky).isMatch
    }

    /// Normalizes punctuation/whitespace/casing to make product name matching resilient across firmware revisions.
    static func normalizeProductName(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func matchesDuckyOneName(_ normalized: String) -> Bool {
        // Handles "ducky one", "ducky one2", "ducky one 2", "ducky one3", "ducky one 3", "duckyone", "duckyone2"
        if normalized.contains("duckyone") {
            return true
        }
        guard normalized.contains("ducky") else {
            return false
        }
        // Check for "one" token (possibly immediately followed by a generation digit like "one2", "one3")
        let tokens = normalized.split(separator: " ")
        return tokens.contains { token in
            token == "one" || token == "one2" || token == "one3" || token == "one4"
        }
    }
}
