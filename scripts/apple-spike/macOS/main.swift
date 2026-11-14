import Foundation

guard CommandLine.arguments.count == 4 else {
    fputs("usage: apple-spike receive FIXTURE STATE_DIR | reply STATE_DIR OUTPUT\n", stderr)
    exit(2)
}
do {
    switch CommandLine.arguments[1] {
    case "receive":
        try AppleCryptoSpike.receive(
            input: URL(fileURLWithPath: CommandLine.arguments[2]),
            stateDirectory: URL(fileURLWithPath: CommandLine.arguments[3])
        )
        print("PASS macOS Swift received both MLS adapters")
    case "reply":
        try AppleCryptoSpike.reply(
            stateDirectory: URL(fileURLWithPath: CommandLine.arguments[2]),
            output: URL(fileURLWithPath: CommandLine.arguments[3])
        )
        print("PASS macOS Swift restored both MLS states after process restart")
    default:
        fputs("invalid mode\n", stderr)
        exit(2)
    }
} catch {
    fputs("Apple crypto spike failed: \(error)\n", stderr)
    exit(1)
}
