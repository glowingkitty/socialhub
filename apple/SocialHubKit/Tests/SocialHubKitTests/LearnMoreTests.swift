// Learn more (LearnMore.swift, LearnMoreSamples.swift): the shared topics file decodes to the seven
// sections in order, every text a topic names resolves in English and German, code links point at
// the current file on main without line numbers, and the samples are the web's invented people.
//
// Web counterparts: frontend/tests/unit/learn-more.spec.ts, frontend/src/lib/learn-more.ts,
// frontend/src/lib/learn-more-samples.ts
import XCTest
@testable import SocialHubKit

final class LearnMoreTests: XCTestCase {
    override func setUp() {
        L10n.use(defaults: UserDefaults(suiteName: "LearnMoreTests-\(UUID().uuidString)")!)
    }

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private func file(_ path: String) throws -> Data {
        try Data(contentsOf: Self.root.appendingPathComponent(path))
    }

    private func topics() throws -> [LearnMoreTopic] {
        try LearnMoreTopics.decode(file("frontend/src/lib/learn-more-topics.json"))
    }

    /// `namespace.key` → text of one language's catalog files.
    private func catalog(_ language: String) throws -> [String: String] {
        var out: [String: String] = [:]
        for namespace in ["learnMore", "featurePrivacy"] {
            let data = try file("frontend/src/lib/i18n/messages/\(language)/\(namespace).json")
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            for (key, value) in json { if let text = value as? String { out["\(namespace).\(key)"] = text } }
        }
        return out
    }

    /// German values in the app's String Catalog (generated from the shared catalog).
    private func catalogGerman() throws -> [String: String] {
        let data = try file("apple/SocialHub/Resources/Localization/Localizable.xcstrings")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: Any])
        var out: [String: String] = [:]
        for (key, entry) in strings {
            guard let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any],
                  let german = localizations["de"] as? [String: Any],
                  let unit = german["stringUnit"] as? [String: Any],
                  let value = unit["value"] as? String else { continue }
            out[key] = value
        }
        return out
    }

    func testTheSharedTopicsFileDecodesToTheSevenSectionsInOrder() throws {
        let topics = try topics()
        XCTAssertEqual(topics.map(\.id.rawValue), ["connect", "remember", "chats", "posts", "events", "spaces", "projects"])
        XCTAssertEqual(topics.map(\.id), LearnMoreTopic.ID.allCases)
        XCTAssertEqual(topics.map(\.glyph), ["qr", "met", "chat", "posts", "events", "community", "projects"])
        XCTAssertEqual(topics.filter { $0.setting != nil }.map(\.id), [.connect, .chats, .events, .spaces])
        XCTAssertTrue(topics.allSatisfy { $0.setting == nil || SettingsGroup(rawValue: $0.setting!) != nil },
                      "every setting is a Settings group")
        XCTAssertTrue(topics.allSatisfy { !$0.sources.isEmpty && !$0.dataTypes.isEmpty })
        XCTAssertEqual(topics[0].sources.first, LearnMoreTopic.Source(kind: .app, path: "crates/socialhub-crypto/src/qr.rs", topic: "Qr"))
    }

    func testEveryTextATopicNamesResolvesInEnglishAndGerman() throws {
        let english = try catalog("en"), german = try catalog("de"), app = try catalogGerman()
        for topic in try topics() {
            for key in LearnMoreText.keys(for: topic) {
                let text = LearnMoreText.lookup(key)
                XCTAssertNotNil(text, "\(key) has no accessor in LearnMoreText.lookup")
                // Without the app bundle the accessor returns its compiled-in English: the right key.
                XCTAssertEqual(text, english[key], key)
                XCTAssertFalse((german[key] ?? "").isEmpty, "\(key) has no German text")
                XCTAssertFalse((app[key] ?? "").isEmpty, "\(key) is missing from the German String Catalog")
            }
        }
        // The fixed texts of the page and sheet, with their placeholders.
        for key in english.keys.filter({ $0.hasPrefix("learnMore.") || $0.hasPrefix("featurePrivacy.") }) {
            XCTAssertFalse((german[key] ?? "").isEmpty, "\(key) has no German text")
        }
        for key in ["learnMore.privacyOf", "featurePrivacy.seeCode", "featurePrivacy.seeApp", "featurePrivacy.seeTable",
                    "featurePrivacy.seeDoc", "featurePrivacy.seeTest", "featurePrivacy.seeSetup"] {
            XCTAssertTrue(english[key]?.contains("{topic}") == true, key)
            XCTAssertTrue(german[key]?.contains("{topic}") == true, key)
            XCTAssertTrue(app[key]?.contains("%1$@") == true, key)
        }
    }

    func testHeadingsAndLinkLabelsUsePlainWords() throws {
        let topics = try topics()
        XCTAssertEqual(LearnMoreText.title(.chats), "Chat and call")
        XCTAssertEqual(LearnMoreText.body(.connect), "Scan each other’s QR code.")
        XCTAssertEqual(LearnMoreText.sheetTitle(.chats), "Privacy: Chat and call")
        XCTAssertEqual(LearnMoreText.sourceLabel(topics[0].sources[0]), "See the app code for QR codes")
        XCTAssertEqual(LearnMoreText.sourceLabel(topics[0].sources[1]), "See the test for QR codes")
        let card = LearnMoreText.dataCard("privateProfile")
        XCTAssertEqual(card.title, "Private profile")
        XCTAssertEqual(LearnMoreTopic.dataKey("privateProfile"), "dataPrivateProfile")
    }

    func testCodeLinksOpenTheCurrentFileOnMainWithoutLineNumbers() throws {
        for topic in try topics() {
            for source in topic.sources {
                let link = source.url.absoluteString
                XCTAssertTrue(link.hasPrefix("https://github.com/glowingkitty/socialhub/blob/main/")
                              || link.hasPrefix("https://github.com/glowingkitty/socialhub/tree/main/"), link)
                XCTAssertNil(source.url.fragment, "\(link) has a line anchor")
                XCTAssertNil(source.url.query, link)
                XCTAssertFalse(link.range(of: #"#L\d+|:\d+$"#, options: .regularExpression) != nil, link)
                XCTAssertFalse(link.hasSuffix("/"), link)
                XCTAssertTrue(FileManager.default.fileExists(atPath: Self.root.appendingPathComponent(source.path).path),
                              "\(source.path) is gone")
            }
        }
        XCTAssertEqual(LearnMoreTopics.sourceURL("frontend/src/lib/").absoluteString,
                       "https://github.com/glowingkitty/socialhub/tree/main/frontend/src/lib")
        XCTAssertEqual(LearnMoreTopics.sourceURL("crates/socialhub-crypto/src/mls.rs").absoluteString,
                       "https://github.com/glowingkitty/socialhub/blob/main/crates/socialhub-crypto/src/mls.rs")
    }

    func testEveryIconIsADrawing() throws {
        for topic in try topics() {
            XCTAssertFalse(SVGPath.parse(LearnMoreGlyph.path(topic.glyph)).isEmpty, topic.glyph)
        }
        for path in [LearnMoreGlyph.process, LearnMoreGlyph.who, LearnMoreGlyph.more, LearnMoreGlyph.limit,
                     LearnMoreGlyph.technical, LearnMoreGlyph.privacy, LearnMoreGlyph.info] {
            XCTAssertFalse(SVGPath.parse(path).isEmpty, path)
        }
    }

    func testTheSamplesAreTheWebsInventedPeople() throws {
        let web = try String(decoding: file("frontend/src/lib/learn-more-samples.ts"), as: UTF8.self)
        let samples = LearnMoreSamples.self
        let texts: [String] = [samples.mia.name, samples.ole.name, samples.ana.name, samples.kai.name, samples.meeting.name,
                     samples.meeting.date ?? "", samples.event.title, samples.space.title, samples.project.title,
                     samples.project.description, samples.post.text] + samples.messages.map(\.message.text)
        for text in texts { XCTAssertTrue(web.contains(text), "\(text) is not in learn-more-samples.ts") }
        let page = try String(decoding: file("frontend/src/lib/components/LearnMorePage.tsx"), as: UTF8.self)
        XCTAssertTrue(page.contains(samples.connectCode))
        // Generated avatars only, from the web's seeds (`generatedAvatarSrc("learn-more-sample-…")`).
        for person in [samples.mia, samples.ole, samples.ana, samples.kai] {
            XCTAssertTrue(person.avatar.isEmpty)
            XCTAssertTrue(person.id.hasPrefix("learn-more-sample-"))
            XCTAssertTrue(web.contains("learn-more-sample-${id}"))
        }
        XCTAssertEqual(samples.call.call, CallRecord(media: "audio", outcome: .completed, seconds: 312, outgoing: true))
        XCTAssertEqual(samples.chat.postQuantum, true)
        XCTAssertEqual(samples.here.map(\.met), [true, false, false])
    }
}
