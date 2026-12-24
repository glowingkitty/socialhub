// i18n-ignore-file: invented sample people, places and messages for the Learn more pictures, English like the web's.
// The invented sample people of the Learn more use cases (docs/specs/learn-more.md): generated
// avatars, no photos, made-up names and places, so nobody can mistake them for real people. The
// person ids are the web's avatar seeds (`learn-more-sample-<name>`), so the generated avatars are
// the same pictures as on the web.
//
// Web counterpart: frontend/src/lib/learn-more-samples.ts
import Foundation

public enum LearnMoreSamples {
    private static func person(_ id: String, _ name: String, _ tagline: String, _ interests: [String]) -> Person {
        var person = Person.live(id: "learn-more-sample-\(id)", name: name, handle: "sample_\(id)", connected: true)
        person.location = "Berlin"
        person.tagline = tagline
        person.about = tagline
        person.interests = interests
        return person
    }

    public static let mia = person("mia", "Mia Example", "Builds tiny robots, loves good coffee.", ["making", "technology"])
    public static let ole = person("ole", "Ole Sample", "Bikes, maps and long walks.", ["cycling"])
    public static let ana = person("ana", "Ana Demo", "Draws on the train.", ["drawing", "art"])
    public static let kai = person("kai", "Kai Placeholder", "Repairs everything twice.", ["crafts"])

    /// The invented address in the sample QR code (no real connection token).
    public static let connectCode = "https://example.org/sample-connect-code"

    /// Where you met Mia (an invented meetup).
    public static let meeting = MeetingPlace(name: "Sample Robot Meetup", city: "Berlin", date: "2026-11-14")

    /// The one-to-one chat the "how you met" card belongs to (post-quantum, like the web sample).
    public static let chat = Conversation(id: "learn-more-sample-chat", personIds: [mia.id], title: mia.name, unread: 0,
                                          messages: [], postQuantum: true)

    public static let messages: [(message: Message, own: Bool)] = [
        (Message(id: "learn-more-sample-1", authorId: mia.id,
                 text: "Great meeting you at the robot meetup! Want to build the line follower together?", time: "18:02"), false),
        (Message(id: "learn-more-sample-2", authorId: "me", text: "Yes! Saturday at the makerspace?", time: "18:05"), true),
    ]

    public static let call: Message = {
        var message = Message(id: "learn-more-sample-call", authorId: "me", text: "", time: "18:20")
        message.call = CallRecord(media: "audio", outcome: .completed, seconds: 312, outgoing: true)
        return message
    }()

    public static let post = Post(id: "learn-more-sample-post", authorId: ana.id,
                                  text: "Finished the little robot from the meetup. It follows lines now! (sample)",
                                  time: "1 h ago", audience: "met", liked: true, likes: 5, comments: [])

    /// An event or space as its card shows it.
    public struct Gathering: Sendable {
        public let id: String
        public let title: String
        public let line1: String
        public let line2: String
        public let people: [Person]
    }

    public static let event = Gathering(id: "learn-more-sample-event", title: "Repair Café (sample)", line1: "Sat, Jan 9",
                                        line2: "14:00–17:00", people: [mia, kai])
    public static let space = Gathering(id: "learn-more-sample-space", title: "Sample Makerspace", line1: "600 m away",
                                        line2: "", people: [ana, ole])

    /// The people checked in at the sample space (Ana you've met, the others not).
    public static let here: [HerePerson] = [HerePerson(person: ana, met: true), HerePerson(person: ole, met: false),
                                            HerePerson(person: kai, met: false)]

    public static let project = Project(id: "learn-more-sample-project", title: "Line-following robots (sample)",
                                        description: "Building small robots together, one weekend at a time.",
                                        image: "", memberIds: [mia.id, ana.id, kai.id], spaceId: "")
}
