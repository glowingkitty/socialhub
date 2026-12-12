import Foundation
import Network

/// The vendor SDKs own their URLSessions. Start them on an unmetered connection and cancel
/// their structured task if that connection is lost. The SDK can reuse files on the next try.
enum UnmeteredModelDownload {
    private struct ConnectionLost: Error {}

    static func run<Result: Sendable>(
        waiting: @Sendable (Bool) -> Void,
        operation: @escaping @Sendable () async throws -> Result
    ) async throws -> Result {
        while true {
            try Task.checkCancellation()
            do { return try await attempt(waiting: waiting, operation: operation) }
            catch is ConnectionLost { continue }
        }
    }

    private static func attempt<Result: Sendable>(
        waiting: @Sendable (Bool) -> Void,
        operation: @escaping @Sendable () async throws -> Result
    ) async throws -> Result {
        let monitor = NWPathMonitor()
        let paths = AsyncStream<Bool>.makeStream(bufferingPolicy: .bufferingNewest(1))
        monitor.pathUpdateHandler = { path in
            paths.continuation.yield(path.status == .satisfied && !path.isExpensive && !path.isConstrained &&
                (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)))
        }
        monitor.start(queue: DispatchQueue(label: "socialhub.model-download-network"))
        defer { monitor.cancel(); paths.continuation.finish() }

        var stream = paths.stream.makeAsyncIterator()
        awaitingConnection: while let available = await stream.next() {
            if available { break awaitingConnection }
            waiting(true)
        }
        try Task.checkCancellation()
        waiting(false)
        return try await withThrowingTaskGroup(of: Result.self) { group in
            group.addTask(operation: operation)
            group.addTask {
                for await available in paths.stream where !available { throw ConnectionLost() }
                throw CancellationError()
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }
}
