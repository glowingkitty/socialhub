// About me: the messenger circles (the same round buttons as the contact form). Signal,
// WhatsApp, Telegram, Instagram, other link, phone and email, only those with a value, each
// opening its deep link. What the person shared themselves has no badge; what you added has a
// small lock (only visible to you, kept in your own contact data). The plus circle adds one;
// "Edit" changes or removes your own entries.
//
// `PrivateMessengersView`: a SocialHub person (your additions live in your contact record
// linked to their profile, hidden from contact lists) or a saved contact (its own fields).
// Saved through the app's contact save path (AppModel.saveContact → backend.contacts).
// `OwnSharedMessengersView`: your own profile, "People who scan your QR see these", stored
// end-to-end encrypted through the core (`profile_shared_set`, read via `profile`).
// Validation and order: SocialHubKit PrivateMessengers.swift / PrivateProfile.swift. The type
// choice uses custom chips, not a stock Picker.
//
// Web counterparts: frontend/src/lib/components/PrivateMessengers.tsx, PrivateMessengers.css,
// frontend/src/lib/components/OwnSharedProfile.tsx, frontend/src/lib/private-messengers.ts,
// frontend/src/lib/components/PlatformIcon.tsx
import SwiftUI
import SocialHubKit

/// What the circle editor is changing: a new entry or (with `replacing`) one of yours.
struct MessengerEditing: Equatable {
    var field: PrivateMessengers.Field
    var value: String
    var replacing: String?
}

struct PrivateMessengersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// A SocialHub person: entries live in your private record linked to their profile.
    var person: Person? = nil
    /// A saved contact: entries are that contact's own (private) fields.
    var contact: SavedContact? = nil
    /// What the person shared themselves (shown without a lock).
    var shared: [PrivateMessengers.Entry] = []

    private var record: SavedContact? {
        if let contact { return model.state.contacts.first { $0.id == contact.id } ?? contact }
        guard let person else { return nil }
        return PrivateMessengers.record(for: person.id, in: model.state.contacts)
    }

    private var name: String {
        let full = contact.map(ContactBook.displayName) ?? person?.name ?? ""
        let first = ProfileInfo.firstName(full)
        return first.isEmpty ? "them" : first
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("Ways to reach \(name)")
                .font(.lexend(18, .semibold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("contact-methods-heading")
            MessengerCirclesView(
                entries: PrivateMessengers.merged(shared: shared, own: PrivateMessengers.entries(record)),
                locks: true,
                addLabel: "Add a way to reach \(name)",
                onSave: save,
                onRemove: remove
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ways to reach \(name)")
        .accessibilityIdentifier("private-messengers")
    }

    private func baseDraft() -> ContactDraft {
        PrivateMessengers.draft(record: record, personId: person?.id ?? "", name: person?.name ?? "")
    }

    /// Saves the draft; an emptied private record (not a saved contact) is removed instead.
    private func store(_ draft: ContactDraft) {
        if contact == nil, let record, PrivateMessengers.entries(draft).isEmpty {
            model.deleteContact(record.id)
        } else {
            model.saveContact(draft, id: record?.id)
        }
    }

    private func save(_ current: MessengerEditing) async -> String? {
        switch PrivateMessengers.with(baseDraft(), current.field, current.value, replacing: current.replacing) {
        case .error(let message):
            return message
        case .draft(let next):
            store(next)
            let what = [.phone, .email, .other].contains(current.field) ? current.field.label.lowercased() : current.field.label
            model.notify("Saved. Only you can see this \(what).")
            return nil
        }
    }

    private func remove(_ entry: PrivateMessengers.Entry) async {
        store(PrivateMessengers.without(baseDraft(), entry.id))
        model.notify("\(entry.field.label) removed.")
    }
}

/// Your own profile (live accounts and guests): the messengers people see after scanning
/// your QR, end-to-end encrypted in your private profile.
struct OwnSharedMessengersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let live: LiveSession
    @State private var shared: JSONValue?

    var body: some View {
        Group {
            if let shared {
                VStack(spacing: 10) {
                    Text("Ways to reach me")
                        .font(.lexend(18, .semibold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("People who scan your QR see these")
                        .font(.lexend(13))
                        .foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("own-shared-hint")
                    MessengerCirclesView(entries: PrivateProfile.ownEntries(shared), locks: false,
                                         addLabel: "Add a way to reach you",
                                         onSave: { await save($0, base: shared) },
                                         onRemove: { await remove($0, base: shared) })
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Shared with people who scan your QR")
                .accessibilityIdentifier("own-shared-messengers")
            }
        }
        .task { shared = (try? await live.sharedProfile()) ?? [:] }
    }

    private func store(_ draft: ContactDraft, base: JSONValue) async -> Bool {
        do {
            shared = try await live.setSharedProfile(PrivateProfile.sharedObject(base, with: draft))
            return true
        } catch {
            if CoreErrors.code(error) != CoreError.profileRequired.code { model.notify(CoreErrors.message(error)) }
            return false
        }
    }

    private func save(_ current: MessengerEditing, base: JSONValue) async -> String? {
        switch PrivateMessengers.with(PrivateProfile.ownDraft(base), current.field, current.value, replacing: current.replacing) {
        case .error(let message):
            return message
        case .draft(let next):
            guard await store(next, base: base) else { return "" }
            model.notify("Saved. People who scan your QR will see it.")
            return nil
        }
    }

    private func remove(_ entry: PrivateMessengers.Entry, base: JSONValue) async {
        _ = await store(PrivateMessengers.without(PrivateProfile.ownDraft(base), entry.id), base: base)
    }
}

/// The circles, the plus, the Edit toggle and the small add/change form.
struct MessengerCirclesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let entries: [PrivateMessengers.Entry]
    /// Your own additions get a lock (a person's or contact's About); on your own profile
    /// everything is what you share, so nothing is locked.
    let locks: Bool
    let addLabel: String
    /// nil when saved; an error to show otherwise ("" keeps the form open without a message).
    let onSave: (MessengerEditing) async -> String?
    let onRemove: (PrivateMessengers.Entry) async -> Void

    @State private var editing: MessengerEditing?
    @State private var editMode = false
    @State private var error = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    private func mine(_ entry: PrivateMessengers.Entry) -> Bool { !entry.shared }

    var body: some View {
        VStack(spacing: 10) {
            ChipFlow(spacing: 16, lineSpacing: 14, centered: true) {
                ForEach(entries) { entry in cell(entry) }
                addCell
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            if entries.contains(where: mine) {
                Button {
                    editMode.toggle()
                    editing = nil
                    error = ""
                } label: {
                    Text(editMode ? "Done" : "Edit")
                        .font(.lexend(14, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(editMode ? [.isSelected] : [])
                .accessibilityIdentifier("private-edit-toggle")
            }
            if let editing { form(editing) }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
    }

    // MARK: Circles

    private func icon(_ entry: PrivateMessengers.Entry) -> PlatformIconView {
        if let platform = entry.profilePlatform { return PlatformIconView(platform, size: 48) }
        return switch entry.field {
        case .phone: PlatformIconView(phone: 48)
        case .email, .other: PlatformIconView(.link, size: 48)
        case .signal: PlatformIconView(.signal, size: 48)
        case .whatsapp: PlatformIconView(.whatsapp, size: 48)
        case .telegram: PlatformIconView(.telegram, size: 48)
        case .instagram: PlatformIconView(.instagram, size: 48)
        case .bluesky: PlatformIconView(.bluesky, size: 48)
        case .mastodon: PlatformIconView(.mastodon, size: 48)
        }
    }

    private func openLabel(_ entry: PrivateMessengers.Entry) -> String {
        if let platform = entry.profilePlatform { return "Open \(platform.displayName) \(entry.value)" }
        return switch entry.field {
        case .phone: "Call \(entry.value)"
        case .email: "Email \(entry.value)"
        case .other: "Open \(entry.value)"
        default: "Open \(entry.field.label) \(entry.value)"
        }
    }

    private func cell(_ entry: PrivateMessengers.Entry) -> some View {
        let locked = locks && mine(entry)
        let privacy = locked ? ", only visible to you" : ""
        return VStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                Group {
                    if editMode && mine(entry) {
                        Button {
                            let value = entry.profilePlatform != nil || entry.field == .signal ? entry.href ?? entry.value : entry.value
                            start(MessengerEditing(field: entry.field, value: value, replacing: entry.id))
                        } label: {
                            icon(entry)
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel("Edit \(entry.field.label) \(entry.value)")
                        .accessibilityIdentifier("private-edit-\(entry.field.rawValue)")
                    } else if locks, let href = entry.href, let url = URL(string: href) {
                        Button { openURL(url) } label: { icon(entry) }
                            .buttonStyle(.pressableFlat)
                            .accessibilityLabel(openLabel(entry) + privacy)
                            .accessibilityValue(locked ? "private" : "shared")
                            .accessibilityIdentifier("messenger-\(entry.field.rawValue)")
                    } else if locks && entry.field == .signal {
                        Button {
                            model.notify(Pasteboard.copy(entry.value) ? "Signal username copied." : "Couldn’t copy the Signal username.")
                        } label: { icon(entry) }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel("Copy Signal username \(entry.value)" + privacy)
                        .accessibilityValue(locked ? "private" : "shared")
                        .accessibilityIdentifier("messenger-signal")
                    } else {
                        icon(entry)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(entry.field.label) \(entry.value)" + privacy)
                            .accessibilityValue(locked ? "private" : "shared")
                            .accessibilityAddTraits(.isImage)
                            .accessibilityIdentifier("messenger-\(entry.field.rawValue)")
                    }
                }
                .frame(width: 48, height: 48)
                .padding(.leading, 8)
                if editMode && mine(entry) {
                    Button { Task { await remove(entry) } } label: {
                        Text("×")
                            .font(.lexend(14, .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.hex(0xb3261e)))
                    }
                    .buttonStyle(.pressableFlat)
                    .disabled(busy)
                    .offset(x: 42, y: -4)
                    .accessibilityLabel("Remove \(entry.field.label) \(entry.value)")
                    .accessibilityIdentifier("private-remove-\(entry.field.rawValue)")
                }
            }
            .frame(width: 64, height: 48, alignment: .topLeading)
            let host = entry.href.flatMap { URL(string: $0)?.host }
            let caption = entry.profilePlatform?.displayName
                ?? (entry.field == .other ? (host?.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression) ?? entry.field.label)
                                          : entry.field.label)
            Text(caption)
                .font(.lexend(11))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 64)
                .accessibilityHidden(true)
            if entry.field == .signal && entry.href == nil {
                Text(entry.value)
                    .font(.lexend(11))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 64)
            }
        }
        .frame(width: 64)
    }

    private var addCell: some View {
        VStack(spacing: 4) {
            Button {
                error = ""
                editMode = false
                if editing != nil && editing?.replacing == nil { editing = nil } else { start(MessengerEditing(field: .signal, value: "")) }
            } label: {
                Text("+")
                    .font(.lexend(25.6))
                    .foregroundStyle(theme.accent)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(theme.surface))
                    .overlay(Circle().strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(addLabel)
            .accessibilityValue(editing != nil && editing?.replacing == nil ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("private-add")
            Text("Add").font(.lexend(11)).foregroundStyle(theme.muted).accessibilityHidden(true)
        }
        .frame(width: 64)
    }

    // MARK: Form

    private func form(_ current: MessengerEditing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Type").font(.lexend(13)).foregroundStyle(theme.muted)
            ChipFlow(spacing: 6, lineSpacing: 6) {
                ForEach(PrivateMessengers.Field.allCases) { field in
                    FilterChip(title: field.label, selected: current.field == field, identifier: "private-type-\(field.rawValue)") {
                        guard current.replacing == nil else { return }
                        error = ""
                        editing?.field = field
                    }
                    .disabled(current.replacing != nil && current.field != field)
                }
            }
            Text(current.field.label).font(.lexend(13)).foregroundStyle(theme.muted)
            TextField(current.field.label, text: Binding(get: { editing?.value ?? "" }, set: { error = ""; editing?.value = $0 }),
                      prompt: fieldPrompt(current.field.placeholder, theme))
                .fieldBox()
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(current.field == .phone || current.field == .whatsapp ? .phonePad
                              : current.field == .email ? .emailAddress : .default)
                #endif
                .focused($focused)
                .onSubmit(save)
                .accessibilityIdentifier("private-input")
            if !error.isEmpty {
                Text(error)
                    .font(.lexend(13))
                    .foregroundStyle(Color.hex(0xb3261e))
                    .accessibilityIdentifier("private-error")
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { editing = nil; error = "" } label: {
                    Text("Cancel").font(.lexend(13.6)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Capsule().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("private-cancel")
                Button(action: save) {
                    Text("Save").font(.lexend(13.6, .semibold)).foregroundStyle(theme.inverse)
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                .accessibilityIdentifier("private-save")
            }
        }
        .frame(maxWidth: 360)
        .onAppear { focused = true }
    }

    // MARK: Actions

    private func start(_ next: MessengerEditing) {
        error = ""
        editing = next
        focused = true
    }

    private func save() {
        guard let current = editing, !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            if let message = await onSave(current) {
                error = message
                if !message.isEmpty { AccessibilityNotification.Announcement(message).post() }
            } else {
                editing = nil
                error = ""
            }
        }
    }

    private func remove(_ entry: PrivateMessengers.Entry) async {
        guard !busy else { return }
        busy = true
        await onRemove(entry)
        busy = false
        if !entries.contains(where: mine) { editMode = false }
    }
}
