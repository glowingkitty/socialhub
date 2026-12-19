// Words for conference schedules (docs/specs/conference-schedules.md). Web counterpart: the
// `conference.*` strings of the web client.
//
// Most words are the shared catalog's (`L10n.Events.ticketRequired`, `cancelled`, `atConference`,
// `importedFooter`, `openAtSource`, the change texts: the web client's). The few Apple-only texts
// below are not in the catalog yet (it lives under frontend/): each carries its English and German
// wording and the bundle wins once the key `conference.<name>` exists (`L10n.lookup`). The list of
// keys is in apple/README.md "Conference schedules".
import Foundation

public enum ConferenceText {
    private static func text(_ key: String, en: String, de: String) -> String {
        L10n.lookup("conference.\(key)") ?? (L10n.language == "de" ? de : en)
    }

    private static func format(_ key: String, en: String, de: String, _ args: [L10n.Arg]) -> String {
        String(format: text(key, en: en, de: de), locale: L10n.locale, arguments: args.map(\.value))
    }

    public static var ticketRequired: String { L10n.Events.ticketRequired }
    public static var cancelled: String { L10n.Events.cancelled }
    public static var selfOrganised: String { text("selfOrganised", en: "Self-organised", de: "Selbst organisiert") } // i18n-ignore: catalog fallback
    /// "Mark 40C3 as Going or Interested first to star sessions".
    public static func starHint(name: String) -> String { L10n.Events.starNeedsConference(name: name) }
    public static var importedFooter: String { L10n.Events.importedFooter }
    public static var openAtSource: String { L10n.Events.openAtSource }
    public static var sessions: String { text("sessions", en: "Sessions", de: "Programmpunkte") } // i18n-ignore: catalog fallback
    public static var changeTitle: String { L10n.Events.changeNotificationTitle }

    /// "At 40C3" and, for a ticketed conference, "At 40C3 · ticket required".
    public static func searchResult(name: String, ticketRequired: Bool) -> String {
        ticketRequired ? L10n.Events.atConferenceTicket(name: name) : L10n.Events.atConference(name: name)
    }

    public static func interestedTalkOne(name: String) -> String {
        format("interestedTalkOne", en: "%1$@ is interested in this talk", de: "%1$@ interessiert sich für diesen Vortrag", [.string(name)]) // i18n-ignore: catalog fallback
    }

    public static func interestedTalkMore(name: String, others: Int) -> String {
        let one = others == 1
        return format(one ? "interestedTalkMoreOne" : "interestedTalkMoreOther",
                      en: one ? "%1$@ and %2$lld other you met are interested in this talk" // i18n-ignore: catalog fallback
                          : "%1$@ and %2$lld others you met are interested in this talk", // i18n-ignore: catalog fallback
                      de: one ? "%1$@ und %2$lld weitere Person, die du getroffen hast, interessieren sich für diesen Vortrag" // i18n-ignore: catalog fallback
                          : "%1$@ und %2$lld weitere Personen, die du getroffen hast, interessieren sich für diesen Vortrag", // i18n-ignore: catalog fallback
                      [.string(name), .int(others)])
    }

    /// "Was: Sun 27 Dec 10:35 · Hexenhaus".
    public static func wasAt(_ was: String) -> String {
        format("wasAt", en: "Was: %1$@", de: "Vorher: %1$@", [.string(was)]) // i18n-ignore: catalog fallback
    }

    public static func sessionCancelled(title: String) -> String {
        format("sessionCancelled", en: "%1$@, cancelled", de: "%1$@, abgesagt", [.string(title)]) // i18n-ignore: catalog fallback
    }

    public static var scheduleSource: String { text("scheduleSource", en: "Schedule source", de: "Quelle des Programms") } // i18n-ignore: catalog fallback
}
