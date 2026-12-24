import XCTest
@testable import SocialHubKit

// docs/specs/calls.md "Call sounds" and "Leave a message" (Marco, 12 Dec 2026); web
// tests/flows/call-tones.spec.ts and call-leave-message.spec.ts.
final class CallTonesTests: XCTestCase {
    private func call(_ phase: CallPhase, incoming: Bool = false, ended: CallEnd? = nil, id: String = "c1") -> CallView {
        var view = CallView(id: id, chatId: "chat", personId: "lena", title: "Lena", incoming: incoming, phase: phase)
        view.ended = ended
        return view
    }

    func testTheRingbackIsTheEuropeanRingingTone() {
        XCTAssertEqual(CallTone.ringback.notes, [CallTone.Note(frequencies: [425], start: 0, length: 1, volume: 0.12)])
        XCTAssertEqual(CallTone.ringback.period, 5)
        let samples = CallTone.ringback.samples(sampleRate: 8000)
        XCTAssertEqual(samples.count, 40_000)
        XCTAssertGreaterThan(samples[0..<8000].map(abs).max()!, 0.1)
        XCTAssertEqual(samples[8000...].map(abs).max()!, 0)
        XCTAssertEqual(CallTone.busy.notes.map(\.start), [0, 1, 2])
        XCTAssertEqual(CallTone.unreached.notes.map(\.frequencies), [[660], [550], [440]])
        XCTAssertNil(CallTone.connect.period)
    }

    func testCuesFollowTheCall() {
        // Outgoing: ringback from the first moment, once; it continues during connection setup, then the chime.
        XCTAssertEqual(CallTone.cue(from: nil, to: call(.calling), systemRings: true), .loop(.ringback))
        XCTAssertNil(CallTone.cue(from: call(.calling), to: call(.ringing), systemRings: true))
        // The live call gets its server id after the start: still the same call.
        XCTAssertNil(CallTone.cue(from: call(.calling, id: "pending-1"), to: call(.calling, id: "c9"), systemRings: true))
        XCTAssertNil(CallTone.cue(from: call(.ringing), to: call(.connecting), systemRings: true))
        XCTAssertEqual(CallTone.cue(from: nil, to: call(.connecting), systemRings: true), .loop(.ringback))
        XCTAssertEqual(CallTone.cue(from: call(.connecting), to: call(.active), systemRings: true), .play(.connect))
        XCTAssertNil(CallTone.cue(from: call(.active), to: call(.active), systemRings: true))
        // Ends.
        XCTAssertEqual(CallTone.cue(from: call(.ringing), to: call(.ended, ended: .busy), systemRings: true), .play(.busy))
        XCTAssertEqual(CallTone.cue(from: call(.ringing), to: call(.ended, ended: .declined), systemRings: true), .play(.unreached))
        XCTAssertEqual(CallTone.cue(from: call(.calling), to: call(.ended, ended: .failed), systemRings: true), .play(.unreached))
        XCTAssertEqual(CallTone.cue(from: call(.active), to: call(.ended, ended: .completed), systemRings: true), .play(.ended))
        XCTAssertEqual(CallTone.cue(from: call(.ringing), to: nil, systemRings: true), .stop)
        XCTAssertNil(CallTone.cue(from: call(.ended, ended: .busy), to: nil, systemRings: true))
        // Incoming: CallKit rings on iPhone and iPad; the Mac and the demo ring in the app.
        XCTAssertNil(CallTone.cue(from: nil, to: call(.incoming, incoming: true), systemRings: true))
        XCTAssertEqual(CallTone.cue(from: nil, to: call(.incoming, incoming: true), systemRings: false), .loop(.ring))
        XCTAssertEqual(CallTone.cue(from: call(.incoming, incoming: true), to: call(.connecting, incoming: true), systemRings: false), .stop)
        // A new call after an ended one in the same chat rings back again.
        XCTAssertEqual(CallTone.cue(from: call(.ended, ended: .busy), to: call(.calling, id: "c2"), systemRings: true), .loop(.ringback))
    }

    func testOnlySwitchingOnTheLocalCameraPlaysTheVideoConfirmation() {
        let audio = call(.active)
        var video = audio
        video.camera = true
        XCTAssertEqual(CallTone.cue(from: audio, to: video, systemRings: true), .play(.connect))
        XCTAssertNil(CallTone.cue(from: video, to: audio, systemRings: true))
        var flipped = video
        flipped.facing = .back
        XCTAssertNil(CallTone.cue(from: video, to: flipped, systemRings: true))
    }

    func testLeaveAMessageAfterFiveSecondsOrAtOnceWhenUnreached() {
        let offers = LeaveMessage()
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertNil(offers.offer(call(.calling), now: t0))
        XCTAssertNil(offers.offer(call(.ringing), now: t0.addingTimeInterval(4.9)))
        XCTAssertEqual(offers.offer(call(.ringing), now: t0.addingTimeInterval(5)), .voice)
        var video = call(.ended, ended: .busy, id: "c2")
        video.media = .video
        XCTAssertEqual(offers.offer(video, now: t0.addingTimeInterval(6)), .video)
        // Declined at once, in a new call in the same chat.
        XCTAssertNil(offers.offer(call(.calling, id: "c3"), now: t0.addingTimeInterval(10)))
        XCTAssertEqual(offers.offer(call(.ended, ended: .declined, id: "c3"), now: t0.addingTimeInterval(11)), .voice)
        // Answered calls, calls you ended and incoming calls never offer it.
        var answered = call(.active, id: "c4")
        answered.startedAt = t0
        XCTAssertNil(offers.offer(answered, now: t0.addingTimeInterval(30)))
        var hastyCancel = call(.ended, ended: .cancelled, id: "c5")
        hastyCancel.chatId = "other-chat"
        XCTAssertNil(offers.offer(hastyCancel, now: t0.addingTimeInterval(40)))
        // Cancelled after it rang for five seconds (the offer was on the call screen): the call
        // screen is gone at once, so the chat shows the compact prompt instead.
        var patient = call(.calling, id: "c7")
        patient.chatId = "patient-chat"
        XCTAssertNil(offers.offer(patient, now: t0.addingTimeInterval(60)))
        patient.phase = .ended
        patient.ended = .cancelled
        XCTAssertEqual(offers.offer(patient, now: t0.addingTimeInterval(66)), .voice)
        XCTAssertNil(offers.offer(call(.incoming, incoming: true, id: "c6"), now: t0.addingTimeInterval(50)))
    }

    func testUnreachedOutgoingCallsStayOnScreen() {
        XCTAssertTrue(call(.ended, ended: .declined).keepsEndedScreen)
        XCTAssertTrue(call(.ended, ended: .busy).keepsEndedScreen)
        XCTAssertTrue(call(.ended, ended: .missed).keepsEndedScreen)
        XCTAssertTrue(call(.ended, ended: .guestLimit).keepsEndedScreen)
        XCTAssertTrue(CallEnd.guestLimit.keepsReason && CallEnd.notAllowed.keepsReason && CallEnd.networkPeer.keepsReason)
        XCTAssertFalse(CallEnd.declined.keepsReason || CallEnd.cancelled.keepsReason || CallEnd.missed.keepsReason)
        XCTAssertFalse(call(.ended, ended: .cancelled).keepsEndedScreen)
        XCTAssertFalse(call(.ended, incoming: true, ended: .declined).keepsEndedScreen)
        var answered = call(.ended, ended: .completed)
        answered.startedAt = Date()
        XCTAssertFalse(answered.keepsEndedScreen)
        XCTAssertFalse(call(.ringing).keepsEndedScreen)
    }

    func testGroupCallsOfferItOnlyWhileNobodyJoined() {
        let offers = LeaveMessage()
        let t0 = Date(timeIntervalSince1970: 1000)
        var group = call(.calling, id: "g1")
        group.group = GroupCallState(starterId: "me", starterName: "Me")
        XCTAssertNil(offers.offer(group, now: t0))
        XCTAssertEqual(offers.offer(group, now: t0.addingTimeInterval(5)), .voice)
        let other = CallParticipant(id: "p2", personId: "lena", name: "Lena")
        group.group?.participants = [other]
        group.phase = .active
        XCTAssertNil(offers.offer(group, now: t0.addingTimeInterval(6)))
        group.phase = .ended
        group.ended = .completed
        XCTAssertNil(offers.offer(group, now: t0.addingTimeInterval(7)))
        var nobody = call(.ended, ended: .nobodyJoined, id: "g2")
        nobody.chatId = "other-group"
        nobody.group = GroupCallState(starterId: "me", starterName: "Me")
        XCTAssertEqual(offers.offer(nobody, now: t0), .voice)
    }
}
