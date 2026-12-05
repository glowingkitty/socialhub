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
    enum Marker { case lock, globe }

    @Environment(\.theme) private var theme
    /// Who sees it: "People you’ve met" or "Everyone".
    let label: String
    let marker: Marker
    let value: String
    let placeholder: String
    let maxLength: Int
    var multiline = false
    var city = false
    var hint: String? = nil
    let identifier: String
    /// Bumped from outside (the header's name tap) to start editing.
    var startRequest = 0
    /// Saves; throws with a server code or `OwnAbout.Problem` when it can't.
    let onSave: (String, CityOption?) async throws -> Void

    private enum Status { case idle, saving, saved }

    @State private var editing = false
    @State private var draft = ""
    @State private var status = Status.idle
    @State private var error = ""
    @State private var options: [CityOption] = []
    @State private var cancelling = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                switch marker {
                case .lock: LockGlyph(size: 12)
                case .globe: GlobeGlyph().stroke(lineWidth: 1.2).frame(width: 12, height: 12).accessibilityHidden(true)
                }
                Text(label)
            }
            .font(.lexend(12, .semibold))
            .foregroundStyle(theme.muted)
            .accessibilityElement(children: .combine)
            if editing { editor } else { shown }
            if let hint, !editing {
                Text(hint)
                    .font(.lexend(12))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            statusLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        .task(id: startRequest) { if startRequest > 0 { start() } }
        .task(id: city && editing ? draft : nil) { await lookUp() }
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
        .accessibilityLabel(value.isEmpty ? "\(placeholder). \(label)" : "\(label): \(value). Edit")
        .accessibilityIdentifier("\(identifier)-value")
    }

    // MARK: Editing

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(label, text: Binding(get: { draft }, set: { next in
                draft = String(next.prefix(maxLength))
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
                Text("\(draft.count)/\(maxLength)")
                    .font(.lexend(12).monospacedDigit())
                    .foregroundStyle(theme.muted)
                    .accessibilityLabel("\(draft.count) of \(maxLength) characters")
                    .accessibilityIdentifier("\(identifier)-count")
                Spacer(minLength: 0)
                Button {
                    cancelling = true
                    cancel()
                } label: {
                    Text("Cancel").font(.lexend(14)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).frame(minHeight: 32)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("\(identifier)-cancel")
                Button { save() } label: {
                    HStack(spacing: 4) {
                        ProfileGlyph(kind: .check, size: 14)
                        Text(status == .saving ? "Saving…" : "Save").font(.lexend(14, .semibold))
                    }
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 12).frame(minHeight: 32)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .disabled(status == .saving)
                .accessibilityLabel("Save \(label)")
                .accessibilityIdentifier("\(identifier)-save")
            }
        }
    }

    private var suggestions: some View {
        VStack(spacing: 4.8) {
            ForEach(options, id: \.label) { option in
                Button {
                    draft = option.label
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
        .accessibilityLabel("City suggestions")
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
        draft = value
        error = ""
        status = .idle
        cancelling = false
        editing = true
        DispatchQueue.main.async { focused = true }
    }

    private func cancel() {
        draft = value
        error = ""
        options = []
        editing = false
    }

    private func save(picked: CityOption? = nil) {
        guard status != .saving else { return }
        let next = OwnAbout.cleaned(draft)
        if next == value.trimmingCharacters(in: .whitespacesAndNewlines) {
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
                AccessibilityNotification.Announcement("\(label): saved").post()
            } catch {
                status = .idle
                self.error = OwnAbout.errorText(error)
                AccessibilityNotification.Announcement(self.error).post()
            }
        }
    }

    /// Suggestions after a short pause (web: 300 ms, at least two letters, not the saved city).
    private func lookUp() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard city, editing, text.count >= 2, text != value else { options = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await PlaceLookup.cities(text)) ?? []
        guard !Task.isCancelled else { return }
        options = found.filter { $0.label != text }
    }
}
