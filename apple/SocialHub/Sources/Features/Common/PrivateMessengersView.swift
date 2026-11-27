// "Only visible to you": add, change and remove how you reach someone (Signal, WhatsApp,
// Telegram, Instagram, phone, email, another link). Never shared with them or anyone else and
// kept apart from what they shared themselves. For a SocialHub person the entries live in your
// own contact record linked to their profile (hidden from contact lists); for a saved contact
// they are that contact's own fields, and this editor replaces the read-only "You can contact
// me via" list (heading kept). Saved through the app's contact save path (AppModel.saveContact
// → backend.contacts), so it lands wherever contacts are stored. Validation and order:
// SocialHubKit PrivateMessengers.swift. The type choice uses custom chips, not a stock Picker.
//
// Web counterparts: frontend/src/lib/components/PrivateMessengers.tsx, PrivateMessengers.css,
// frontend/src/lib/private-messengers.ts, frontend/src/lib/components/PlatformIcon.tsx
import SwiftUI
import SocialHubKit

struct PrivateMessengersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    /// A SocialHub person: entries live in your private record linked to their profile.
    var person: Person? = nil
    /// A saved contact: entries are that contact's own (private) fields.
    var contact: SavedContact? = nil

    private struct Editing: Equatable {
        var field: PrivateMessengers.Field
        var value: String
        var replacing: String?
    }

    @State private var editing: Editing?
    @State private var error = ""
    @FocusState private var focused: Bool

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
        let entries = PrivateMessengers.entries(record)
        VStack(spacing: 12) {
            Text(contact != nil ? "You can contact me via" : "Your ways to reach \(name)")
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
                Text("Only visible to you. Never shared with \(name) or anyone else.")
                    .font(.lexend(12))
            }
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("private-hint")
            if entries.isEmpty {
                Text("Nothing saved yet. Add \(name)’s Signal, WhatsApp, Telegram, Instagram, phone, email or another link.")
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("private-empty")
            } else {
                VStack(spacing: 8) {
                    ForEach(entries) { entry in row(entry) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Only visible to you")
                .accessibilityIdentifier("private-list")
            }
            if let editing {
                form(editing)
            } else {
                Button { start(Editing(field: .signal, value: "")) } label: {
                    Text("Add a way to reach \(name)")
                        .font(.lexend(13.6, .medium))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.accentSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("private-add")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14).padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("private-messengers")
    }

    // MARK: Rows

    private func icon(_ field: PrivateMessengers.Field) -> PlatformIconView {
        switch field {
        case .phone: PlatformIconView(phone: 36)
        case .email, .other: PlatformIconView(.link, size: 36)
        case .signal: PlatformIconView(.signal, size: 36)
        case .whatsapp: PlatformIconView(.whatsapp, size: 36)
        case .telegram: PlatformIconView(.telegram, size: 36)
        case .instagram: PlatformIconView(.instagram, size: 36)
        }
    }

    private func openLabel(_ entry: PrivateMessengers.Entry) -> String {
        switch entry.field {
        case .phone: "Call \(entry.value)"
        case .email: "Email \(entry.value)"
        case .other: "Open \(entry.value)"
        default: "Open \(entry.field.label) \(entry.value)"
        }
    }

    private func row(_ entry: PrivateMessengers.Entry) -> some View {
        HStack(spacing: 10) {
            if let href = entry.href, let url = URL(string: href) {
                Button { openURL(url) } label: { icon(entry.field) }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(openLabel(entry))
                    .accessibilityIdentifier("private-open-\(entry.field.rawValue)")
            } else {
                icon(entry.field).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.field.label).font(.lexend(11)).foregroundStyle(theme.muted)
                Text(entry.value).font(.lexend(13.6)).foregroundStyle(theme.ink).lineLimit(1).truncationMode(.middle)
                if let note = entry.note {
                    Text(note).font(.lexend(11)).foregroundStyle(theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("private-value-\(entry.field.rawValue)")
            action("Edit", label: "Edit \(entry.field.label) \(entry.value)", identifier: "private-edit-\(entry.field.rawValue)") {
                start(Editing(field: entry.field, value: entry.value, replacing: entry.id))
            }
            action("Remove", label: "Remove \(entry.field.label) \(entry.value)", identifier: "private-remove-\(entry.field.rawValue)") {
                remove(entry)
            }
        }
    }

    private func action(_ title: String, label: String, identifier: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title)
                .font(.lexend(12, .medium))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    // MARK: Form

    private func form(_ current: Editing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Type").font(.lexend(11)).foregroundStyle(theme.muted)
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
            Text(current.field.label).font(.lexend(11)).foregroundStyle(theme.muted)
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
                    .font(.lexend(12))
                    .foregroundStyle(Color.hex(0xb3261e))
                    .accessibilityIdentifier("private-error")
            }
            HStack(spacing: 10) {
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
                .accessibilityIdentifier("private-save")
            }
        }
        .onAppear { focused = true }
    }

    // MARK: Actions

    private func start(_ next: Editing) {
        error = ""
        editing = next
        focused = true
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

    private func save() {
        guard let current = editing else { return }
        switch PrivateMessengers.with(baseDraft(), current.field, current.value, replacing: current.replacing) {
        case .error(let message):
            error = message
            AccessibilityNotification.Announcement(message).post()
        case .draft(let next):
            store(next)
            editing = nil
            error = ""
            let what = [.phone, .email, .other].contains(current.field) ? current.field.label.lowercased() : current.field.label
            model.notify("Saved. Only you can see \(name)’s \(what).")
        }
    }

    private func remove(_ entry: PrivateMessengers.Entry) {
        store(PrivateMessengers.without(baseDraft(), entry.id))
        model.notify("\(entry.field.label) removed.")
    }
}
