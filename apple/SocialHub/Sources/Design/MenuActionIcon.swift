// Web counterpart: frontend/src/lib/components/ActionIcon.tsx.
import SwiftUI

enum MenuActionIcon: String {
    case history, edit, paid, audience, pin, unlink, download, report, block, delete, chat, group
    case reply, copy, unpin, forward, select
    case selectText = "select-text"
    case summarize, speak
    /// Check-ins (docs/specs/check-ins.md): a pin, leaving, and "Nobody".
    case here, leave, lock

    var path: String {
        switch self {
        case .history: "M3 11a9 9 0 1 1 2.6 7.4M3 5v6h6M12 7v5l3 2"
        case .edit: "M4 20l5-1 11-11-4-4L5 15zM14 6l4 4"
        case .paid: "M3 6h18v12H3zM3 10h18m-14 4h3"
        case .audience: "M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0M8 12a4 9 0 1 0 8 0 4 9 0 1 0-8 0M3 12h18"
        case .pin: ChatActionStyle.pin
        case .unlink: "M10 7l2-2a5 5 0 0 1 7 7l-2 2m-3 3-2 2a5 5 0 0 1-7-7l2-2m-3-6 16 16"
        case .download: "M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4"
        case .report: "M5 22V3h14l-3 5 3 5H5"
        case .block: "M3 12a9 9 0 1 0 18 0 9 9 0 1 0-18 0M6 6l12 12"
        case .delete: ChatActionStyle.path(.delete)
        case .reply: "M9 7 4 12l5 5M4 12h10a6 6 0 0 1 6 6v1"
        case .copy: "M11 8h6a3 3 0 0 1 3 3v6a3 3 0 0 1-3 3h-6a3 3 0 0 1-3-3v-6a3 3 0 0 1 3-3zM16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"
        case .unpin: ChatActionStyle.pin + "M3 3l18 18"
        case .forward: "M15 7l5 5-5 5M20 12H10a6 6 0 0 0-6 6v1"
        case .select: "M3.5 12a8.5 8.5 0 1 0 17 0 8.5 8.5 0 1 0-17 0m5 0 2.5 2.5 4.5-5"
        case .selectText: "M5 5h14M5 5v3m14-3v3M5 19h14M5 19v-3m14 3v-3M8 9h8m-4 0v6"
        // Sparkles: the same glyph as the web's ActionIcon `summarize`.
        case .speak: "M11 5 6 9H3v6h3l5 4zm4 4a4 4 0 0 1 0 6m3-9a8 8 0 0 1 0 12"
        case .summarize: "M10 4.5 11.6 9.4 16.5 11l-4.9 1.6L10 17.5l-1.6-4.9L3.5 11l4.9-1.6L10 4.5Zm8-2 .8 2.2L21 5.5l-2.2.8L18 8.5l-.8-2.2L15 5.5l2.2-.8L18 2.5Z"
        case .chat: "M20 17H9l-5 3V5h16zM8 9h8m-8 4h5"
        case .here: "M12 21s-7-6.1-7-11a7 7 0 0 1 14 0c0 4.9-7 11-7 11zM9.5 10a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0"
        case .leave: "M14 4h5v16h-5M10 8l-4 4 4 4M6 12h10"
        case .lock: "M7 11h10a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2zM8 11V8a4 4 0 0 1 8 0v3"
        case .group: "M6 8a3 3 0 1 0 6 0 3 3 0 1 0-6 0M3 20v-3a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v3M16 5a3 3 0 0 1 0 6m5 9v-3a4 4 0 0 0-3-4"
        }
    }
}
