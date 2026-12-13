import Foundation
import IOKit

/// Raw USB device string descriptors read directly from IOKit `IOUSBHostDevice` entries (zero permissions required).
/// macOS `hidutil list --ndjson` can omit `Manufacturer` or replace `Product` with a generic string on composite
/// Holtek/Nuvoton keyboards (such as Ducky One 2 TKL `DKON1887`); enriching from `IOUSBHostDevice` recovers them.
public struct IOUSBDeviceDescriptor: Equatable, Sendable {
    public let vendorID: Int
    public let productID: Int
    public let locationID: Int?
    public let productName: String?
    public let vendorName: String?

    public init(
        vendorID: Int,
        productID: Int,
        locationID: Int?,
        productName: String?,
        vendorName: String?
    ) {
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.productName = productName
        self.vendorName = vendorName
    }
}

public enum IOUSBMetadataReader {
    /// Reads connected USB device descriptors directly from IOKit without requiring any privacy permissions.
    public static func readConnectedUSBDevices() -> [IOUSBDeviceDescriptor] {
        var descriptors = readDevices(matchingClass: "IOUSBHostDevice")
        if descriptors.isEmpty {
            descriptors = readDevices(matchingClass: "IOUSBDevice")
        }
        return descriptors
    }

    /// Enriches USB `HIDKeyboardDevice` records with missing `manufacturer` or non-placeholder `productName`
    /// strings from matching `IOUSBDeviceDescriptor` entries.
    public static func enrichKeyboards(
        _ keyboards: [HIDKeyboardDevice],
        with descriptors: [IOUSBDeviceDescriptor]
    ) -> [HIDKeyboardDevice] {
        guard !descriptors.isEmpty else { return keyboards }

        struct ExactKey: Hashable {
            let vendorID: Int
            let productID: Int
            let locationID: Int?
        }

        struct HardwareKey: Hashable {
            let vendorID: Int
            let productID: Int
        }

        var byExact: [ExactKey: IOUSBDeviceDescriptor] = [:]
        var byHardware: [HardwareKey: IOUSBDeviceDescriptor] = [:]

        for desc in descriptors {
            let exact = ExactKey(vendorID: desc.vendorID, productID: desc.productID, locationID: desc.locationID)
            if byExact[exact] == nil {
                byExact[exact] = desc
            }
            let hw = HardwareKey(vendorID: desc.vendorID, productID: desc.productID)
            if byHardware[hw] == nil {
                byHardware[hw] = desc
            }
        }

        return keyboards.map { kb in
            guard kb.isUSB else { return kb }

            let exact = ExactKey(vendorID: kb.vendorID, productID: kb.productID, locationID: kb.locationID)
            let hw = HardwareKey(vendorID: kb.vendorID, productID: kb.productID)
            guard let desc = byExact[exact] ?? byHardware[hw] else {
                return kb
            }

            let enrichedName: String
            if let usbProduct = cleanedNonEmpty(desc.productName),
               HIDKeyboardDevice.shouldPreferProductName(usbProduct, over: kb.productName) {
                enrichedName = usbProduct
            } else {
                enrichedName = kb.productName
            }

            let enrichedManufacturer: String?
            if let existing = cleanedNonEmpty(kb.manufacturer) {
                enrichedManufacturer = existing
            } else {
                enrichedManufacturer = cleanedNonEmpty(desc.vendorName)
            }

            if enrichedName == kb.productName && enrichedManufacturer == kb.manufacturer {
                return kb
            }

            return HIDKeyboardDevice(
                productName: enrichedName,
                manufacturer: enrichedManufacturer,
                vendorID: kb.vendorID,
                productID: kb.productID,
                locationID: kb.locationID,
                transport: kb.transport,
                serviceRegistryIDs: kb.serviceRegistryIDs
            )
        }
    }

    // MARK: - Private IOKit Helpers

    private static func readDevices(matchingClass: String) -> [IOUSBDeviceDescriptor] {
        guard let matching = IOServiceMatching(matchingClass) else {
            return []
        }

        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS, iterator != 0 else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var results: [IOUSBDeviceDescriptor] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            guard let vendorID = intProperty(for: service, key: "idVendor"),
                  let productID = intProperty(for: service, key: "idProduct") else {
                continue
            }

            let locationID = intProperty(for: service, key: "locationID")
                ?? intProperty(for: service, key: "LocationID")
            let productName = stringProperty(for: service, key: "USB Product Name")
                ?? stringProperty(for: service, key: "kUSBProductString")
            let vendorName = stringProperty(for: service, key: "USB Vendor Name")
                ?? stringProperty(for: service, key: "kUSBVendorString")

            results.append(
                IOUSBDeviceDescriptor(
                    vendorID: vendorID,
                    productID: productID,
                    locationID: locationID,
                    productName: cleanedNonEmpty(productName),
                    vendorName: cleanedNonEmpty(vendorName)
                )
            )
        }
        return results
    }

    private static func intProperty(for service: io_registry_entry_t, key: String) -> Int? {
        guard let cfValue = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        if let number = cfValue as? NSNumber {
            return number.intValue
        }
        return nil
    }

    private static func stringProperty(for service: io_registry_entry_t, key: String) -> String? {
        guard let cfValue = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return cfValue as? String
    }

    private static func cleanedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
