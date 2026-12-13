import Foundation

public enum HIDBackendError: LocalizedError, Equatable, Sendable {
    case executableNotFound(String)
    case commandFailed(exitCode: Int32, stderr: String)
    case serializationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Required macOS utility not found at \(path)."
        case .commandFailed(let exitCode, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "hidutil exited with status \(exitCode)."
            }
            return "hidutil failed (\(exitCode)): \(trimmed)"
        case .serializationFailed(let detail):
            return "Failed to encode HID mapping payload: \(detail)"
        }
    }
}

/// Abstraction over macOS HID enumeration and per-device `UserKeyMapping` application.
public protocol KeyboardHIDBackend: Sendable {
    func listAllKeyboards() async throws -> [HIDKeyboardDevice]
    func applyMapping(_ rules: [KeyMappingRule], to device: HIDKeyboardDevice) async throws
    func clearMapping(from device: HIDKeyboardDevice) async throws
    func clearMappingSync(from device: HIDKeyboardDevice) throws
    func readActiveMappingStatus(for device: HIDKeyboardDevice) async throws -> Bool
    func equivalentCommand(rules: [KeyMappingRule], device: HIDKeyboardDevice) -> String
}

/// Native macOS backend powered by Apple's built-in `/usr/bin/hidutil` (Technical Note TN2450).
/// Targets only the matched USB keyboard's HID services so Apple / built-in keyboards remain unaffected.
public final class HIDUtilBackend: KeyboardHIDBackend, Sendable {
    public let executablePath: String

    public init(executablePath: String = "/usr/bin/hidutil") {
        self.executablePath = executablePath
    }

    public func listAllKeyboards() async throws -> [HIDKeyboardDevice] {
        let output = try await runCommand(arguments: [
            "list",
            "--ndjson",
            "--matching",
            #"{"PrimaryUsagePage":1,"PrimaryUsage":6}"#
        ])
        let records = Self.parseNDJSON(output)
        let keyboards = HIDKeyboardDevice.groupFromServices(records)
        let usbDescriptors = IOUSBMetadataReader.readConnectedUSBDevices()
        return IOUSBMetadataReader.enrichKeyboards(keyboards, with: usbDescriptors)
    }

    public func applyMapping(_ rules: [KeyMappingRule], to device: HIDKeyboardDevice) async throws {
        let matchJSON = try Self.encodeMatchingJSON(for: device)
        let payloadJSON = try Self.encodeUserKeyMappingJSON(rules: rules)
        _ = try await runCommand(arguments: [
            "property",
            "--matching", matchJSON,
            "--set", payloadJSON
        ])
    }

    public func clearMapping(from device: HIDKeyboardDevice) async throws {
        try await applyMapping([], to: device)
    }

    public func clearMappingSync(from device: HIDKeyboardDevice) throws {
        let matchJSON = try Self.encodeMatchingJSON(for: device)
        let payloadJSON = try Self.encodeUserKeyMappingJSON(rules: [])
        _ = try runCommandSync(arguments: [
            "property",
            "--matching", matchJSON,
            "--set", payloadJSON
        ])
    }

    public func readActiveMappingStatus(for device: HIDKeyboardDevice) async throws -> Bool {
        let matchJSON = try Self.encodeMatchingJSON(for: device)
        let output = try await runCommand(arguments: [
            "property",
            "--matching", matchJSON,
            "--get", "UserKeyMapping"
        ])
        return Self.parseHasActiveUserKeyMapping(output)
    }

    public func equivalentCommand(rules: [KeyMappingRule], device: HIDKeyboardDevice) -> String {
        let matchJSON = (try? Self.encodeMatchingJSON(for: device)) ?? "{}"
        let payloadJSON = Self.encodeReadableUserKeyMappingJSON(rules: rules)
        return "hidutil property --matching '\(matchJSON)' --set '\(payloadJSON)'"
    }

    // MARK: - Parsing & Encoding Helpers (Public for Testing)

    public static func parseNDJSON(_ output: String) -> [HIDServiceRecord] {
        let decoder = JSONDecoder()
        var records: [HIDServiceRecord] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("{"), let data = line.data(using: .utf8) else {
                continue
            }
            if let record = try? decoder.decode(HIDServiceRecord.self, from: data) {
                records.append(record)
            }
        }
        return records
    }

    public static func encodeMatchingJSON(for device: HIDKeyboardDevice) throws -> String {
        let dict = device.hidUtilMatchingDictionary()
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            throw HIDBackendError.serializationFailed("matching dictionary for \(device.productName)")
        }
        return json
    }

    public static func encodeUserKeyMappingJSON(rules: [KeyMappingRule]) throws -> String {
        let entries = rules.map { $0.hidUtilDictionary }
        let payload: [String: Any] = ["UserKeyMapping": entries]
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            throw HIDBackendError.serializationFailed("UserKeyMapping rules")
        }
        return json
    }

    /// Formats a human-readable `hidutil` JSON string using `0x7000000XX` hex notation for diagnostics/copying.
    public static func encodeReadableUserKeyMappingJSON(rules: [KeyMappingRule]) -> String {
        if rules.isEmpty {
            return #"{"UserKeyMapping":[]}"#
        }
        let items = rules.map { rule in
            #"{"HIDKeyboardModifierMappingSrc":\#(rule.source.hexString),"HIDKeyboardModifierMappingDst":\#(rule.destination.hexString)}"#
        }.joined(separator: ",")
        return #"{"UserKeyMapping":[\#(items)]}"#
    }

    /// Parses output from `hidutil property --matching ... --get UserKeyMapping`.
    /// Returns true only when at least one matched HID service is reported AND EVERY matched service
    /// has an active non-empty mapping (catching both `(null)` and empty `()` on secondary NKRO/6KRO interfaces).
    public static func parseHasActiveUserKeyMapping(_ output: String) -> Bool {
        var serviceBlocks: [String] = []
        var currentBlockLines: [String] = []

        for rawLine in output.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("RegistryID") && trimmed.contains("Key") && trimmed.contains("Value") {
                continue
            }

            if line.contains("UserKeyMapping") {
                if !currentBlockLines.isEmpty {
                    serviceBlocks.append(currentBlockLines.joined(separator: "\n"))
                    currentBlockLines.removeAll(keepingCapacity: true)
                }
                currentBlockLines.append(line)
            } else if !currentBlockLines.isEmpty {
                currentBlockLines.append(line)
            }
        }

        if !currentBlockLines.isEmpty {
            serviceBlocks.append(currentBlockLines.joined(separator: "\n"))
        }

        guard !serviceBlocks.isEmpty else {
            return false
        }

        return serviceBlocks.allSatisfy { block in
            block.contains("HIDKeyboardModifierMappingSrc") && !block.contains("(null)")
        }
    }

    // MARK: - Process Execution

    private func runCommand(arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                do {
                    let result = try runCommandSync(arguments: arguments)
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func runCommandSync(arguments: [String]) throws -> String {
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            throw HIDBackendError.executableNotFound(executablePath)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        // Read stderr concurrently to avoid pipe buffer deadlocks if both streams produce large output.
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let stderrBox = DataBox()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        readGroup.wait()
        process.waitUntilExit()

        let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderr = String(data: stderrBox.data, encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            throw HIDBackendError.commandFailed(exitCode: process.terminationStatus, stderr: stderr)
        }

        return stdout
    }
}
