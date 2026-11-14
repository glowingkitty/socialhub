import Foundation
import UIKit

@main
final class SpikeApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        DispatchQueue.global().async {
            let destination = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            do {
                let marker = destination.appendingPathComponent("received.json")
                let reply = destination.appendingPathComponent("apple-reply.json")
                if FileManager.default.fileExists(atPath: reply.path) {
                    return
                }
                if FileManager.default.fileExists(atPath: marker.path) {
                    try AppleCryptoSpike.reply(stateDirectory: destination, output: reply)
                } else {
                    guard let fixture = Bundle.main.url(forResource: "apple-fixture", withExtension: "json") else {
                        throw SpikeError.invalidFixture
                    }
                    try AppleCryptoSpike.receive(input: fixture, stateDirectory: destination)
                }
            } catch {
                let failure = ["error": String(describing: error)]
                if let data = try? JSONSerialization.data(withJSONObject: failure) {
                    try? data.write(to: destination.appendingPathComponent("apple-error.json"), options: .atomic)
                }
            }
        }
        return true
    }
}
