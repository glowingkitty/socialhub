import Foundation

@_silgen_name("socialhub_spike_dispatch")
private func dispatchRust(
    _ input: UnsafePointer<UInt8>?,
    _ length: Int,
    _ output: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
) -> Int32

@_silgen_name("socialhub_spike_free")
private func freeRust(_ output: UnsafeMutablePointer<CChar>?)

enum SpikeError: Error {
    case invalidFixture
    case bridgeFailure(Int32)
    case wrongPlaintext(String)
}

enum AppleCryptoSpike {
    private static func call(_ request: [String: Any]) throws -> [String: Any] {
        let input = try JSONSerialization.data(withJSONObject: request, options: [.sortedKeys])
        var output: UnsafeMutablePointer<CChar>?
        let code = input.withUnsafeBytes { bytes in
            dispatchRust(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, &output)
        }
        guard code == 0, let output else { throw SpikeError.bridgeFailure(code) }
        defer { freeRust(output) }
        let result = try JSONSerialization.jsonObject(with: Data(bytes: output, count: strlen(output)))
        guard let dictionary = result as? [String: Any] else { throw SpikeError.invalidFixture }
        return dictionary
    }

    static func receive(input: URL, stateDirectory: URL) throws {
        try FileManager.default.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: input))
        guard let cases = (fixture as? [String: Any])?["cases"] as? [[String: Any]] else {
            throw SpikeError.invalidFixture
        }
        var adapters: [String] = []
        for item in cases {
            guard let adapter = item["adapter"] as? String,
                  let initialState = item["bob_state"] as? [String: Any],
                  let message = item["message"] as? String,
                  let expected = item["expected_plaintext"] as? String else {
                throw SpikeError.invalidFixture
            }
            let received = try call([
                "op": "mls", "adapter": adapter, "action": "receive",
                "state": initialState, "message": message,
            ])
            guard received["plaintext"] as? String == expected,
                  let receivedState = received["state"] as? [String: Any] else {
                throw SpikeError.wrongPlaintext(adapter)
            }

            // Save the MLS state; a separate process will load it and reply.
            let snapshot = try JSONSerialization.data(withJSONObject: receivedState, options: [.sortedKeys])
            let snapshotURL = stateDirectory.appendingPathComponent("\(adapter)-state.json")
            try snapshot.write(to: snapshotURL, options: .atomic)
            adapters.append(adapter)
        }
        let marker = try JSONSerialization.data(withJSONObject: ["adapters": adapters], options: [.sortedKeys])
        try marker.write(to: stateDirectory.appendingPathComponent("received.json"), options: .atomic)
    }

    static func reply(stateDirectory: URL, output: URL) throws {
        let marker = try JSONSerialization.jsonObject(
            with: Data(contentsOf: stateDirectory.appendingPathComponent("received.json"))
        )
        guard let adapters = (marker as? [String: Any])?["adapters"] as? [String] else {
            throw SpikeError.invalidFixture
        }
        var replies: [String: String] = [:]
        for adapter in adapters {
            let snapshotURL = stateDirectory.appendingPathComponent("\(adapter)-state.json")
            let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: snapshotURL))
            guard let restoredState = restored as? [String: Any] else {
                throw SpikeError.invalidFixture
            }
            let sent = try call([
                "op": "mls", "adapter": adapter, "action": "send",
                "state": restoredState, "plaintext": "aGVsbG8gZnJvbSBhcHBsZQ==",
            ])
            guard let reply = sent["message"] as? String else { throw SpikeError.invalidFixture }
            replies[adapter] = reply
        }
        let payload = try JSONSerialization.data(withJSONObject: ["cases": replies], options: [.sortedKeys])
        try payload.write(to: output, options: .atomic)
    }
}
