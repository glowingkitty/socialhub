import XCTest
@testable import SocialHubKit

final class ReadAloudTests: XCTestCase {
    func testTextStartsTheFullConversationIncludingOriginalVoice() {
        let start = Message(id: "start", authorId: "a", text: "Start here", time: "")
        let voice = Message(id: "voice", authorId: "b", text: "A voice transcript must not be spoken", time: "",
                            media: [ChatMedia(kind: .audio, width: 1, height: 1)])
        let own = Message(id: "own", authorId: "me", text: "I’ll be there", time: "")
        let ownVoice = Message(id: "own-voice", authorId: "me", text: "", time: "",
                               media: [ChatMedia(kind: .audio, width: 1, height: 1)])
        let end = Message(id: "end", authorId: "a", text: "See you soon", time: "")
        let chat = Conversation(id: "chat", personIds: ["a", "b"], title: "Chat", unread: 2,
                                messages: [start, own, voice, ownVoice, end])
        XCTAssertEqual(ReadAloud.messageIDs(in: chat, startingAt: "start"), ["start", "own", "voice", "own-voice", "end"])
        XCTAssertTrue(ReadAloud.messageIDs(in: chat, startingAt: "voice").isEmpty)
        XCTAssertEqual(ReadAloud.messageIDs(in: chat, startingAt: "own"), ["own", "voice", "own-voice", "end"])
        XCTAssertTrue(ReadAloud.messageIDs(in: chat, startingAt: "own-voice").isEmpty)
        let clips = chat.messages.flatMap(ReadAloud.clips)
        XCTAssertEqual(clips.map(\.messageID), ["start", "own", "voice", "own-voice", "end"])
        XCTAssertEqual(clips.map(\.source), [.speech("Start here"), .speech("I’ll be there"), .voice(0), .voice(0), .speech("See you soon")])
        XCTAssertTrue(ReadAloud.canStart(own))
        XCTAssertFalse(ReadAloud.canStart(ownVoice))
        XCTAssertEqual(ReadAloud.content(voice), .voice([0]))
        XCTAssertNil(ReadAloud.text(voice))
        XCTAssertEqual(ReadAloud.content(end), .speech("See you soon"))
        var expired = start
        expired.expiresAt = Date(timeIntervalSince1970: 100)
        XCTAssertNil(ReadAloud.content(expired, now: Date(timeIntervalSince1970: 101)))
    }

    func testOriginalVoiceStartsOnlyTheConsecutiveRunFromItsSender() {
        let audio = ChatMedia(kind: .audio, width: 1, height: 1)
        let first = Message(id: "first", authorId: "a", text: "", time: "", media: [audio])
        let second = Message(id: "second", authorId: "a", text: "Transcript", time: "", media: [audio])
        let text = Message(id: "text", authorId: "a", text: "Text stops the voice run", time: "")
        let other = Message(id: "other", authorId: "b", text: "", time: "", media: [audio])
        let start = VoiceSlot(chatId: "chat", messageId: "first", index: 0)
        let next = VoiceSlot(chatId: "chat", messageId: "second", index: 0)
        XCTAssertEqual(VoicePlaybackRule.next(in: [first, second, text, other], after: start), next)
        XCTAssertNil(VoicePlaybackRule.next(in: [first, second, text, other], after: next))
        XCTAssertNil(VoicePlaybackRule.next(in: [first, second, other], after: next))
        var expired = second
        expired.expiresAt = Date(timeIntervalSince1970: 100)
        XCTAssertNil(VoicePlaybackRule.next(in: [first, expired], after: start, now: Date(timeIntervalSince1970: 101)))
    }

    func testUnreadPositionIncludesVoiceAndExcludesOwnMessages() {
        func message(_ id: String, _ author: String, _ sequence: Int, media: [ChatMedia]? = nil) -> Message {
            var entry = Message(id: id, authorId: author, text: "", time: "", media: media)
            var details = ChatMessageDetails()
            details.sequence = sequence
            entry.details = details
            return entry
        }
        let history = [
            message("earlier", "a", 3),
            message("mine", "me", 4),
            message("first-unread", "a", 5, media: [ChatMedia(kind: .audio, width: 1, height: 1)]),
            message("second-unread", "a", 6),
        ]
        XCTAssertEqual(ChatUnread.first(in: history, count: 2), "first-unread")
        XCTAssertEqual(ChatUnread.first(in: history, count: 0, through: 3), "first-unread")
        XCTAssertNil(ChatUnread.first(in: history, count: 0, through: 6))
    }

    func testUnreadQueueStopsAtItsCapturedEndAcrossPages() {
        func row(_ id: String, _ author: String, _ sequence: Int, voice: Bool = false) -> Message {
            var message = Message(id: id, authorId: author, text: id, time: "",
                                  media: voice ? [ChatMedia(kind: .audio, width: 1, height: 1)] : nil)
            var details = ChatMessageDetails()
            details.sequence = sequence
            message.details = details
            return message
        }
        let first = row("first", "a", 5)
        let own = row("own", "me", 6)
        let voice = row("voice", "b", 7, voice: true)
        let last = row("last", "a", 8)
        let later = row("later", "a", 9)
        let end = ReadAloud.UnreadEnd(last)
        let page1 = end.clips(in: [first, own, voice])
        let page2 = end.clips(in: [last, later])
        XCTAssertFalse(page1.reachedEnd)
        XCTAssertTrue(page2.reachedEnd)
        XCTAssertEqual((page1.clips + page2.clips).map(\.messageID), ["first", "voice", "last"])
        XCTAssertEqual(page1.clips.map(\.source), [.speech("first"), .voice(0)])
        let deletedEnd = end.clips(in: [later])
        XCTAssertTrue(deletedEnd.reachedEnd)
        XCTAssertTrue(deletedEnd.clips.isEmpty)
        XCTAssertFalse(end.isRecordingsOnly(from: first.id, in: [first, own, voice, last], paged: true))
        let audioEnd = ReadAloud.UnreadEnd(voice)
        XCTAssertTrue(audioEnd.isRecordingsOnly(from: own.id, in: [own, voice], paged: true))
        XCTAssertFalse(audioEnd.isRecordingsOnly(from: first.id, in: [first, voice], paged: true))
    }

    func testSpeakNewMessagesNeedsSomethingSpeakableInTheUnreadRows() {
        func row(_ id: String, text: String = "", media: [ChatMedia]? = nil) -> Message {
            Message(id: id, authorId: "a", text: text, time: "", media: media)
        }
        let image = row("image", media: [ChatMedia(kind: .image, width: 1, height: 1)])
        let file = row("file", media: [ChatMedia(kind: .file, width: 1, height: 1)])
        var sticker = row("sticker")
        sticker.sticker = MessageSticker(id: "s", pack: "p", src: "s.png", alt: "s")
        let call = row("last-image", media: [ChatMedia(kind: .image, width: 1, height: 1)])
        let end = ReadAloud.UnreadEnd(call)
        let quiet = [row("read", text: "Already read"), image, file, sticker, call]
        XCTAssertFalse(ReadAloud.hasSpeakableUnread(in: quiet, from: "image", through: end))
        let withText = [row("read", text: "Already read"), image, row("caption", text: "See you at ten"), call]
        XCTAssertTrue(ReadAloud.hasSpeakableUnread(in: withText, from: "image", through: end))
        let withVoice = [image, row("voice", media: [ChatMedia(kind: .audio, width: 1, height: 1)]), call]
        XCTAssertTrue(ReadAloud.hasSpeakableUnread(in: withVoice, from: "image", through: end))
        // Text before the first unread row does not count.
        XCTAssertFalse(ReadAloud.hasSpeakableUnread(in: [row("old", text: "Old"), image, call], from: "image", through: end))
    }

    func testLongMessagesAreSpokenInOrderWithoutTruncation() {
        let first = String(repeating: "first ", count: 40)
        let second = String(repeating: "second ", count: 90)
        let plain = (first + second).trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(ReadAloud.chunks(plain).joined(separator: " "), plain)
        XCTAssertTrue(ReadAloud.chunks(plain).allSatisfy { $0.count <= 240 })
    }
    func testTransportMovesByMessageAndSkipsUnavailableClips() {
        let long = Message(id: "long", authorId: "a", text: String(repeating: "Listen ", count: 60), time: "")
        let voice = Message(id: "voice", authorId: "b", text: "Never synthesize this", time: "",
                            media: [ChatMedia(kind: .audio, width: 1, height: 1)])
        let last = Message(id: "last", authorId: "a", text: "End", time: "")
        let clips = [long, voice, last].flatMap(ReadAloud.clips)
        XCTAssertEqual(clips.map(\.messageID), ["long", "long", "voice", "last"])
        XCTAssertEqual(clips[2].source, .voice(0))
        XCTAssertEqual(ReadAloud.adjacentMessage(in: clips, at: 1, forward: true) { _ in true }, 2)
        XCTAssertEqual(ReadAloud.adjacentMessage(in: clips, at: 3, forward: false) { $0.messageID != "voice" }, 0)
        XCTAssertNil(ReadAloud.adjacentMessage(in: clips, at: 0, forward: false) { _ in true })
    }

    func testOnlyPlaybackInterruptedByTheSystemMayResumeAutomatically() {
        var transport = ReadAloud.Transport()
        transport.interruptionBegan()
        XCTAssertTrue(transport.paused)
        XCTAssertTrue(transport.interruptionEnded(shouldResume: true))
        transport.resume()
        XCTAssertFalse(transport.paused)

        transport.interruptionBegan()
        transport.pause() // The user paused or a headset disconnected during the interruption.
        XCTAssertFalse(transport.interruptionEnded(shouldResume: true))
        XCTAssertTrue(transport.paused)

        transport.resume()
        transport.interruptionBegan()
        XCTAssertFalse(transport.interruptionEnded(shouldResume: false))
        XCTAssertTrue(transport.paused)
    }
    func testStableVoiceAssignmentUsesVisibleGenderAndKeepsTheOwnVoiceFixed() {
        let genders: [String: PeopleGender] = [
            "woman-a": .woman, "woman-b": .woman, "woman-c": .woman,
            "man-a": .man, "man-b": .man, "non-binary": .nonBinary,
            "self-described": .selfDescribe, "prefer-not": .preferNotToSay, "me": .man,
        ]
        let ids = genders.keys.sorted() + ["private", "missing"]
        func assign(_ participants: [String]) -> [String: ReadAloud.Voice] {
            ReadAloud.Voice.assign(chatID: "workshop", participants: Set(participants)) { genders[$0] }
        }
        let voices = assign(ids)
        XCTAssertEqual(voices, assign(Array(ids.reversed())))
        XCTAssertEqual(voices["me"], .own)
        XCTAssertEqual(Set(["woman-a", "woman-b", "woman-c"].compactMap { voices[$0] }), [.f2, .f3, .f4])
        XCTAssertTrue(voices["man-a"]?.rawValue.hasPrefix("M") == true)
        XCTAssertTrue(voices["man-b"]?.rawValue.hasPrefix("M") == true)
        XCTAssertNotEqual(voices["man-a"], voices["man-b"])
        for id in ["private", "missing", "non-binary", "self-described", "prefer-not"] {
            XCTAssertEqual(voices[id], .fallback)
        }
    }

    func testVoicePoolUsesAllAvailableStylesBeforeRepeating() {
        let participants = Set((1...12).map { "man-\($0)" })
        let voices = ReadAloud.Voice.assign(chatID: "crowded-chat", participants: participants) { _ in .man }
        XCTAssertEqual(Set(participants.compactMap { voices[$0] }), [.m1, .m2, .m3, .m4, .m5])
    }
}
