// One field of your own About me, edited in place (owner request, 5 Dec 2026): it shows the
// value (or the placeholder, muted and italic, when empty); a tap turns it into a text field
// with the same text, a "n/max" counter, Cancel and ✓ Save. Leaving the field saves it, as does
// ✓ or Return (single line); Esc or Cancel restores it. "✓ Saved" confirms the save; a failed
// save shows the friendly sentence (OwnAbout.errorText). City fields suggest "City, Country"
// while typing (PlaceLookup.cities, like the contact form).
//
// Web counterparts: frontend/src/lib/components/AboutField.tsx, AboutField.css
import SwiftUI
import SocialHubKit

struct AboutFieldView: View {
    @Environment(\.theme) private var theme
    /// Who sees it: "People you’ve met" or "Everyone" (accessibility only: the audience switch
    /// at the top of About me says it on screen).
    let label: String
    let value: String
    let placeholder: String
    let maxLength: Int
    var multiline = false
    var city = false
    let identifier: String
    /// Bumped from outside (the header's name tap) to start editing.
    var startRequest = 0
    /// Saves; throws with a server code or `OwnAbout.Problem` when it can't.
    let onSave: (String, CityOption?) async throws -> Void

    private enum Status { case idle, saving, saved }

    @State private var editing = false
    @State private var draft = AboutDraft()
    @State private var status = Status.idle
    @State private var error = ""
    @State private var options: [CityOption] = []
    @State private var cancelling = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if editing { editor } else { shown }
            statusLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        // The value may arrive after the field was opened (the private profile loads late).
        .onChange(of: value) { _, late in if editing { draft.follow(late) } }
        .task(id: startRequest) { if startRequest > 0 { start() } }
        .task(id: city && editing ? draft.text : nil) { await lookUp() }
    }

    // MARK: Showing

    private var shown: some View {
        Button(action: start) {
            Text(value.isEmpty ? placeholder : value)
                .font(.lexend(16))
                .italic(value.isEmpty)
                .foregroundStyle(value.isEmpty ? theme.muted : theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .padding(.horizontal, -10)
        .accessibilityLabel(value.isEmpty ? L10n.Story.a11yFieldEmpty(placeholder: placeholder, label: label) : L10n.Story.a11yFieldValue(label: label, value: value))
        .accessibilityIdentifier("\(identifier)-value")
    }

    // MARK: Editing

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(label, text: Binding(get: { draft.text }, set: { next in
                draft.enter(String(next.prefix(maxLength)))
                error = ""
            }), prompt: fieldPrompt(placeholder, theme), axis: multiline ? .vertical : .horizontal)
                .lineLimit(multiline ? 4...12 : 1...1)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                .autocorrectionDisabled(city)
                .focused($focused)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.accent, lineWidth: 1.5))
                .onSubmit { if !multiline { save() } }
                .onKeyPress(.escape) {
                    cancel()
                    return .handled
                }
                .onChange(of: focused) { was, now in
                    // Leaving the field saves what was typed; Cancel and ✓ handle themselves.
                    guard was, !now, editing else { return }
                    if cancelling { cancelling = false; return }
                    save()
                }
                .accessibilityLabel(label)
                .accessibilityIdentifier("\(identifier)-input")
            if city && !options.isEmpty { suggestions }
            HStack(spacing: 8) {
                Text(verbatim: "\(draft.text.count)/\(maxLength)") // i18n-ignore: character count
                    .font(.lexend(12).monospacedDigit())
                    .foregroundStyle(theme.muted)
                    .accessibilityLabel(L10n.Story.a11yCharCount(count: draft.text.count, max: maxLength))
                    .accessibilityIdentifier("\(identifier)-count")
                Spacer(minLength: 0)
                Button {
                    cancelling = true
                    cancel()
                } label: {
                    Text(L10n.Common.cancel).font(.lexend(14)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).frame(minHeight: 32)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("\(identifier)-cancel")
                Button { save() } label: {
                    HStack(spacing: 4) {
                        ProfileGlyph(kind: .check, size: 14)
                        Text(status == .saving ? L10n.Story.saving : L10n.Common.save).font(.lexend(14, .semibold))
                    }
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 12).frame(minHeight: 32)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .disabled(status == .saving)
                .accessibilityLabel(L10n.Story.a11ySaveField(label: label))
                .accessibilityIdentifier("\(identifier)-save")
            }
        }
    }

    private var suggestions: some View {
        VStack(spacing: 4.8) {
            ForEach(options, id: \.label) { option in
                Button {
                    draft.pick(option.label)
                    options = []
                    save(picked: option)
                } label: {
                    Text(option.label)
                        .font(.lexend(15.2))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12.8).padding(.vertical, 9.6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressableFlat)
            }
        }
        .padding(5.6)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Story.a11yCitySuggestions)
        .accessibilityIdentifier("\(identifier)-options")
    }

    @ViewBuilder private var statusLine: some View {
        if !error.isEmpty {
            Text(error)
                .font(.lexend(12))
                .foregroundStyle(Color.hex(0xb3261e))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(identifier)-error")
        } else if status == .saved {
            HStack(spacing: 4) {
                ProfileGlyph(kind: .check, size: 12)
                Text(OwnAbout.saved)
            }
            .font(.lexend(12))
            .foregroundStyle(theme.muted)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("\(identifier)-saved")
        }
    }

    // MARK: Actions

    private func start() {
        draft.begin(value)
        error = ""
        status = .idle
        cancelling = false
        editing = true
        DispatchQueue.main.async { focused = true }
    }

    private func cancel() {
        draft.begin(value)
        error = ""
        options = []
        editing = false
    }

    private func save(picked: CityOption? = nil) {
        guard status != .saving else { return }
        guard let next = draft.change(from: value) else {
            editing = false
            options = []
            return
        }
        status = .saving
        error = ""
        let choice = picked ?? options.first { $0.label == next }
        Task { @MainActor in
            do {
                try await onSave(next, choice)
                editing = false
                options = []
                status = .saved
                AccessibilityNotification.Announcement(L10n.Story.a11yFieldSaved(label: label)).post()
            } catch {
                status = .idle
                self.error = OwnAbout.errorText(error)
                AccessibilityNotification.Announcement(self.error).post()
            }
        }
    }

    /// Suggestions after a short pause (web: 300 ms, at least two letters, not the saved city).
    private func lookUp() async {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard city, editing, text.count >= 2, text != value else { options = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await PlaceLookup.cities(text)) ?? []
        guard !Task.isCancelled else { return }
        options = found.filter { $0.label != text }
    }
}
