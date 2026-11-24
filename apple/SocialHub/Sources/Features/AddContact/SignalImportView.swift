// Web counterparts: frontend/src/lib/components/SignalImport.tsx and frontend/src/lib/pages/SignalImportPage.tsx.
import SwiftUI
import UniformTypeIdentifiers
import SocialHubKit

struct SignalImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let onClose: () -> Void

    @State private var result: SignalResult?
    @State private var progress: Double?
    @State private var task: Task<Void, Never>?
    @State private var runID = UUID()
    @State private var picking = false
    @State private var error = ""
    @State private var selected: Set<String> = []
    @State private var filter = ""
    @State private var saved: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Import from Signal").font(.lexend(21, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    action("Close") { clear(); onClose() }
                }
                if let saved {
                    Text("\(saved) \(saved == 1 ? "contact" : "contacts") added.")
                } else if let result {
                    review(result)
                } else if let progress {
                    Text("Reading Signal export")
                    ProgressView(value: progress).tint(theme.accent).accessibilityLabel("Reading Signal export")
                    action("Cancel", perform: clear)
                } else {
                    introduction
                }
                if !error.isEmpty { Text(error).font(.lexend(14, .bold)) }
            }
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .padding(21)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.page.ignoresSafeArea())
        .accessibilityIdentifier("signal-import")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder, UTType(filenameExtension: "jsonl") ?? .data]) { reply in
            if case .success(let url) = reply { start(url) }
        }
        .onDisappear(perform: clear)
    }

    private var introduction: some View {
        Group {
            Text("Processed only on this device. Selected contacts keep their names, phone numbers and last-contact dates. Nothing is uploaded.")
            Text("In Signal, open **Settings → Chats → Export chat history** where available. Select **main.jsonl** or its export folder.")
            VStack(alignment: .leading, spacing: 8) {
#if os(macOS)
                Text("Drop main.jsonl here")
#else
                Text("Select your Signal export")
#endif
                action("Choose file or folder", primary: true) { picking = true }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.surfaceSoft))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.line, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
#if os(macOS)
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { $0.isFileURL }) else { return false }
                start(url)
                return true
            }
#endif
            action("Try with a sample file") {
                guard let url = Bundle.main.url(forResource: "sample", withExtension: "jsonl") else {
                    error = "Could not open the sample export."
                    return
                }
                start(url)
            }
            .accessibilityIdentifier("signal-sample")
        }
    }

    private func review(_ result: SignalResult) -> some View {
        let keys = SignalContactKeys(model.state.contacts)
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = result.contacts.filter { contact in
            query.isEmpty || contact.name.localizedCaseInsensitiveContains(query) ||
            contact.phones.contains { $0.contains(query) }
        }
        let available = visible.filter { !keys.contains($0) }.map(\.id)
        let all = !available.isEmpty && available.allSatisfy(selected.contains)
        let chosen = result.contacts.filter { selected.contains($0.id) && !keys.contains($0) }
        let count = result.counts.contacts
        return Group {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(count) \(count == 1 ? "contact" : "contacts") found").font(.lexend(16, .bold))
                Text("\(result.counts.recipients) recipient records · \(result.counts.ignoredRecipients) ignored")
                Text("\(result.counts.missingNameOrPhone) missing a name or valid phone · \(result.counts.withoutDirectChat) without a direct chat")
                if result.counts.skippedLines > 0 { Text("\(result.counts.skippedLines) unreadable lines") }
            }
            .font(.lexend(13))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.surfaceSoft))
            if !result.contacts.isEmpty {
                TextField("Search name or number", text: $filter)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line))
                    .accessibilityIdentifier("signal-search")
                checkbox(query.isEmpty ? "Select all" : "Select all matches", checked: all, disabled: available.isEmpty) {
                    if all { selected.subtract(available) } else { selected.formUnion(available) }
                }
                .accessibilityIdentifier("signal-select-all")
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(visible) { contact in
                        let added = keys.contains(contact)
                        Button {
                            if selected.contains(contact.id) { selected.remove(contact.id) }
                            else { selected.insert(contact.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 11) {
                                square(checked: added || selected.contains(contact.id))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(contact.name).font(.lexend(16, .bold))
                                    Text(contact.phones.joined(separator: " · "))
                                    Text((contact.lastMessageDate.map { "Last message \($0)" } ?? "No messages") +
                                         (added ? " · Already added" : ""))
                                        .font(.lexend(13)).foregroundStyle(theme.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityAddTraits(added || selected.contains(contact.id) ? .isSelected : [])
                        .accessibilityIdentifier("signal-contact-\(contact.id)")
                        .disabled(added)
                        Divider()
                    }
                }
                if visible.isEmpty { Text("No contacts match your search.") }
            }
            HStack {
                action("Choose another file", perform: clear)
                Spacer(minLength: 4)
                action("Import selected (\(chosen.count))", primary: true) {
                    var added = 0
                    var existing = SignalContactKeys(model.state.contacts)
                    for contact in chosen where !existing.contains(contact) {
                        var draft = ContactDraft()
                        draft.name = contact.name
                        draft.importSource = "signal"
                        draft.phone = contact.id
                        draft.notes = contact.lastMessageDate.map { "Last contact on Signal: \($0)" }
                        draft.accounts = contact.signalLinks.compactMap { link in
                            ContactLinks.parse(link)?.linkedAccount(id: UUID().uuidString.lowercased(),
                                                                   addedAt: ContactBook.isoNow(), via: "typed")
                        }
                        let savedContact = model.saveContact(draft, id: nil)
                        existing.insert(savedContact)
                        added += 1
                    }
                    clear()
                    saved = added
                }
                .disabled(chosen.isEmpty)
                .opacity(chosen.isEmpty ? 0.5 : 1)
                .accessibilityIdentifier("signal-save")
            }
        }
    }

    private func square(checked: Bool) -> some View {
        Image(systemName: checked ? "checkmark.square.fill" : "square")
            .font(.system(size: 18))
            .foregroundStyle(checked ? theme.accent : theme.muted)
            .accessibilityHidden(true)
    }

    private func checkbox(_ title: String, checked: Bool, disabled: Bool,
                          perform: @escaping () -> Void) -> some View {
        Button(action: perform) { HStack(spacing: 11) { square(checked: checked); Text(title) } }
            .buttonStyle(.pressableFlat)
            .accessibilityAddTraits(checked ? .isSelected : [])
            .disabled(disabled)
    }

    private func action(_ title: String, primary: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.lexend(14))
                .foregroundStyle(primary ? Color.white : theme.ink)
                .padding(.vertical, 9).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(primary ? theme.accent : theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line))
                .shadow(color: theme.buttonShadow, radius: 2, x: 0, y: 2)
        }
        .buttonStyle(.pressable)
    }

    private func clear() {
        runID = UUID()
        task?.cancel()
        task = nil
        result = nil
        progress = nil
        selected.removeAll()
        filter = ""
        error = ""
        saved = nil
    }

    private func start(_ url: URL) {
        clear()
        progress = 0
        let current = runID
        task = Task.detached(priority: .userInitiated) {
            do {
                let parsed = try await SignalExport.read(url) { amount in
                    await MainActor.run { if runID == current { progress = amount } }
                }
                await MainActor.run {
                    guard runID == current else { return }
                    progress = nil
                    result = parsed
                    task = nil
                }
            } catch {
                let text = (error as? SignalReadError)?.text ?? SignalReadError.failed.text
                await MainActor.run {
                    guard runID == current else { return }
                    progress = nil
                    self.error = text
                    task = nil
                }
            }
        }
    }
}

private struct SignalContactKeys {
    var phones: Set<String> = []
    var links: Set<String> = []

    init(_ contacts: [SavedContact]) {
        for contact in contacts { insert(contact) }
    }

    mutating func insert(_ contact: SavedContact) {
        phones.insert(Self.digits(contact.phone))
        for account in contact.accounts ?? [] {
            if let phone = account.phone { phones.insert(Self.digits(phone)) }
            if account.platform == .signal { links.insert(account.href ?? account.raw) }
        }
    }

    func contains(_ contact: SignalContact) -> Bool {
        contact.phones.contains { phones.contains(Self.digits($0)) } ||
            contact.signalLinks.contains { links.contains($0) }
    }

    private static func digits(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber })
    }
}
