// i18n-ignore-file: SVG path data, not UI text
// Row and section icons for settings pages (owner, 23 Dec 2026): original 24×24 line icons, the
// very same path strings as the web's SETTINGS_GLYPHS (frontend/src/lib/components/SettingsGlyph.tsx).
// `node frontend/scripts/settings-check.mjs` fails when the two sets differ.
import Foundation

public enum SettingsGlyph: String, CaseIterable, Sendable {
    case chat, eye, eyeOff, link, findMe, seen, clock, here, mic, photo, shield, block, declined, key, lock, pulse, bell, send, catchUp, cake, calendar, group, call, heart, comment, mail, info, sun, moon, auto, palette, language, card, map
    case storage, download, wifi, cellular, video, file, device, cloud, backup, chip, codes, signOut
    case person, edit, flag, star, search, plus, external, reset, doc, export, contacts, grid, play, problem, upload, trash

    public var path: String {
        switch self {
        case .chat: "M20 17H9l-5 3V5h16zM8 9h8M8 13h5"
        case .eye: "M2.5 12c1-1.8 4.5-6 9.5-6s8.5 4.2 9.5 6c-1 1.8-4.5 6-9.5 6s-8.5-4.2-9.5-6ZM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z"
        case .eyeOff: "M3 3l18 18M10.6 6.1A9.8 9.8 0 0 1 12 6c5 0 8.5 4.2 9.5 6-.5.9-1.5 2.3-2.9 3.6M6.6 7.6C4.6 8.9 3.2 10.8 2.5 12c1 1.8 4.5 6 9.5 6 1.6 0 3-.4 4.3-1.1M9.9 9.9a3 3 0 0 0 4.2 4.2"
        case .link: "M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1.2 1.2M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1.2-1.2"
        case .findMe: "M10 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM3 20c.7-3.2 3.3-5 7-5M16.5 19a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5ZM18.3 18.8l2.2 2.2"
        case .seen: "M2.5 12.5l4 4L15 8M10.5 15l1.5 1.5L20.5 8"
        case .clock: "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17ZM12 7.5V12l3 2"
        case .here: "M12 21s-7-6.1-7-11a7 7 0 0 1 14 0c0 4.9-7 11-7 11ZM12 12.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5Z"
        case .mic: "M12 3a3 3 0 0 1 3 3v6a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3ZM5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21"
        case .photo: "M4 5h16v14H4zM4 15l4-4 4 4 3-3 5 5M9.5 10.5a1.5 1.5 0 1 0 0-3 1.5 1.5 0 0 0 0 3Z"
        case .shield: "M12 3.5L5 6.5v5c0 4.3 2.9 7.9 7 9 4.1-1.1 7-4.7 7-9v-5zM9 12l2 2 4-4"
        case .block: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM5.6 5.6l12.8 12.8"
        case .declined: "M9 14L4 9l5-5M4 9h10.5a5.5 5.5 0 0 1 0 11H11"
        case .key: "M8 15.5a4.5 4.5 0 1 0 0-9 4.5 4.5 0 0 0 0 9ZM12.5 11H21M18 11v3M21 11v2.5"
        case .lock: "M7 10V7.5a5 5 0 0 1 10 0V10M6 10h12v10H6zM12 14v2.5"
        case .pulse: "M3 12h4l2.5-6 5 12 2.5-6H21"
        case .bell: "M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15zM10 20.5a2.2 2.2 0 0 0 4 0"
        case .send: "M3 10l18-7-7 18-3-8z"
        case .catchUp: "M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM3 20c.6-3.3 2.9-5.2 6-5.2 1.3 0 2.5.3 3.4 1M17.5 20.5s-3.5-2.2-3.5-4.6a1.9 1.9 0 0 1 3.5-1 1.9 1.9 0 0 1 3.5 1c0 2.4-3.5 4.6-3.5 4.6Z"
        case .cake: "M4 20h16v-7H4zM4 16c2.7 0 2.7-1.5 4-1.5s1.3 1.5 4 1.5 2.7-1.5 4-1.5 1.3 1.5 4 1.5M12 13V9M12 5.5c.8.9.8 1.7 0 2.5-.8-.8-.8-1.6 0-2.5Z"
        case .calendar: "M4 6h16v14H4zM4 10h16M8 3v5M16 3v5"
        case .group: "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6ZM3 20v-3a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v3M16 5a3 3 0 0 1 0 6M21 20v-3a4 4 0 0 0-3-4"
        case .call: "M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2Z"
        case .heart: "M12 20s-7.5-4.6-7.5-10A4.3 4.3 0 0 1 12 7a4.3 4.3 0 0 1 7.5 3c0 5.4-7.5 10-7.5 10Z"
        case .comment: "M4 5h16v11H9l-5 4zM8 9.5h8M8 12.5h5"
        case .mail: "M4 6h16v12H4zM4 7l8 6 8-6"
        case .info: "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17ZM12 11v5.5M12 7.8h.01"
        case .sun: "M12 16a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4"
        case .moon: "M19.5 14.5A8 8 0 0 1 9.5 4.5a8 8 0 1 0 10 10Z"
        case .auto: "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17ZM12 3.5v17"
        case .palette: "M12 3.5a8.5 8.5 0 1 0 0 17c1.2 0 1.8-.8 1.8-1.7 0-1.3-1-1.6-1-2.6 0-.9.7-1.5 1.7-1.5H17a3.5 3.5 0 0 0 3.5-3.5c0-4.3-3.8-7.7-8.5-7.7ZM8 11h.01M11 7.5h.01M15.5 8.5h.01"
        case .language: "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17ZM3.5 12h17M12 3.5c2.2 2.3 3.3 5.2 3.3 8.5s-1.1 6.2-3.3 8.5M12 3.5C9.8 5.8 8.7 8.7 8.7 12s1.1 6.2 3.3 8.5"
        case .card: "M6 3.5h12v17H6zM9 14.5c.5-1.7 1.6-2.5 3-2.5s2.5.8 3 2.5M12 10a2 2 0 1 0 0-4 2 2 0 0 0 0 4Z"
        case .map: "M3.5 6.5l5.5-2 6 2 5.5-2v13l-5.5 2-6-2-5.5 2zM9 4.5v13M15 6.5v13"
        case .storage: "M4.5 7.5c0-1.9 3.4-3.5 7.5-3.5s7.5 1.6 7.5 3.5-3.4 3.5-7.5 3.5-7.5-1.6-7.5-3.5Zm0 0v9c0 1.9 3.4 3.5 7.5 3.5s7.5-1.6 7.5-3.5v-9M4.5 12c0 1.9 3.4 3.5 7.5 3.5s7.5-1.6 7.5-3.5"
        case .download: "M12 4v11M7.5 10.5 12 15l4.5-4.5M5 19.5h14"
        case .wifi: "M3.5 9.5a12 12 0 0 1 17 0M6.5 12.5a7.8 7.8 0 0 1 11 0M9.5 15.5a3.5 3.5 0 0 1 5 0M12 19h.01"
        case .cellular: "M5 19v-3M9.5 19v-6M14 19v-9M18.5 19V5"
        case .video: "M4 7h11v10H4zM15 10.5l5-3v9l-5-3z"
        case .file: "M7 3.5h6.5l4 4v13H7zM13.5 3.5v4h4"
        case .device: "M8 3.5h8a1 1 0 0 1 1 1v15a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1v-15a1 1 0 0 1 1-1ZM11 18h2"
        case .cloud: "M7.5 18.5a4 4 0 0 1-.6-7.96A5.5 5.5 0 0 1 17.6 9.6a4.5 4.5 0 0 1-.6 8.9z"
        case .backup: "M4 12a8 8 0 1 0 2.4-5.7M4 4.5v3.8h3.8M12 8v4.5l3 2"
        case .chip: "M8 8h8v8H8zM10 4v4M14 4v4M10 16v4M14 16v4M4 10h4M4 14h4M16 10h4M16 14h4"
        case .codes: "M5 6.5h14M5 12h14M5 17.5h9"
        case .signOut: "M14 4.5H6v15h8M10.5 12H20M16.5 8.5 20 12l-3.5 3.5"
        case .person: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm-7 8c.8-3.4 3.6-5.5 7-5.5s6.2 2.1 7 5.5"
        case .edit: "M4.5 19.5h4l10-10-4-4-10 10zM13 7l4 4"
        case .flag: "M6 20.5V4M6 4.5h11.5l-2.5 4 2.5 4H6"
        case .star: "M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.3-4.1 5.9-.9z"
        case .search: "M10.5 17a6.5 6.5 0 1 0 0-13 6.5 6.5 0 0 0 0 13ZM15.3 15.3 20 20"
        case .plus: "M12 5v14M5 12h14"
        case .external: "M14 4.5h5.5V10M19.5 4.5 11 13M17 14v5.5H4.5V7H10"
        case .reset: "M4.5 12a7.5 7.5 0 1 0 2.2-5.3M4.5 4.5v3.8h3.8"
        case .doc: "M7 3.5h7l4 4V20.5H7zM14 3.5v4h4M9.5 12h6M9.5 15.5h6"
        case .export: "M12 15V4M8 7.5 12 4l4 3.5M5 13v6.5h14V13"
        case .contacts: "M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM3 19.5c.6-3 3-4.8 6-4.8s5.4 1.8 6 4.8M16 7.5h5M18.5 5v5"
        case .grid: "M4.5 4.5h6v6h-6zM13.5 4.5h6v6h-6zM4.5 13.5h6v6h-6zM13.5 13.5h6v6h-6z"
        case .play: "M8 5.5v13l10.5-6.5z"
        case .problem: "M20 17H9l-5 3V5h16zM12 8.5V12M12 14.5h.01"
        case .upload: "M12 4v11M8 8l4-4 4 4M5 15v4.5h14V15"
        case .trash: "M5 7h14M10 7V4.5h4V7M7 7l1 13h8l1-13M10.5 10.5v6M13.5 10.5v6"
        }
    }
}
