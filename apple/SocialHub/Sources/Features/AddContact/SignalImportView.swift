// Web counterparts: frontend/src/lib/components/SignalImport.tsx and frontend/src/lib/pages/SignalImportPage.tsx.
import SwiftUI
import UniformTypeIdentifiers
import SocialHubKit

struct SignalImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let onClose: () -> Void

    @State private var source: ContactImportSource?
    @State private var result: ContactImportResult?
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
                    Text(source.map { "Import from \($0.title)" } ?? "Import contacts").font(.lexend(21, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    action("Close") { clear(); onClose() }
                }
                if let source {
                    if let saved {
                        Text("\(saved) \(saved == 1 ? "contact" : "contacts") \(source == .signal ? "added" : "imported").")
                    } else if let result {
                        review(result, source: source)
                    } else if let progress {
                        Text("Reading \(source.title) export")
                        ProgressView(value: progress).tint(theme.accent).accessibilityLabel("Reading \(source.title) export")
                        action("Cancel", perform: clear)
                    } else {
                        introduction(source)
                    }
                    action("Change source") { clear(); self.source = nil }
                } else {
                    Text("Choose where to import contacts from.")
                    HStack(spacing: 12) {
                        action("Signal") { source = .signal }
                        action("Telegram") { source = .telegram }
                    }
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
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .html, UTType(filenameExtension: "jsonl") ?? .data] + (source == .signal ? [.folder] : [])) { reply in
            if case .success(let url) = reply { start(url) }
        }
        .onDisappear(perform: clear)
    }

    private func introduction(_ source: ContactImportSource) -> some View {
        Group {
            Text("Processed only on this device. Nothing is uploaded.")
            if source == .signal {
                Text("In Signal, open **Settings → Chats → Export chat history** where available. Select **main.jsonl** or its export folder. Selected contacts keep their names, phone numbers and last-contact dates.")
            } else {
                Text("On a computer, open **Telegram Desktop → Settings → Advanced → Export Telegram data**. Tick only **Contacts list**, choose **JSON** and select the exported **result.json**.")
                Text("Contacts without a phone number are skipped. A phone-number link opens a chat only if the person has Telegram and allows being found by number.")
            }
            VStack(alignment: .leading, spacing: 8) {
#if os(macOS)
                Text("Drop \(source.filename) here")
#else
                Text("Select \(source.filename)")
#endif
                action(source == .signal ? "Choose file or folder" : "Choose file", primary: true) { picking = true }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.surfaceSoft))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.line, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { $0.isFileURL }) else { return false }
                start(url)
                return true
            }
            action("Try with a sample file") {
                guard let url = Bundle.main.url(forResource: source.sample, withExtension: source.fileExtension) else {
                    error = "Could not open the sample export."
                    return
                }
                start(url)
            }
            .accessibilityIdentifier("signal-sample")
        }
    }

    private func review(_ result: ContactImportResult, source: ContactImportSource) -> some View {
        let keys = ImportedContactIndex(model.state.contacts)
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = result.contacts.filter { contact in
            query.isEmpty || contact.name.localizedCaseInsensitiveContains(query) ||
            contact.phones.contains { $0.contains(query) }
        }
        let available = visible.filter { !keys.plan($0, source: source).alreadyComplete }.map(\.id)
        let all = !available.isEmpty && available.allSatisfy(selected.contains)
        let chosen = result.contacts.filter { selected.contains($0.id) && !keys.plan($0, source: source).alreadyComplete }
        let count = result.counts.contacts
        return Group {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(count) \(count == 1 ? "contact" : "contacts") found").font(.lexend(16, .bold))
                if source == .signal {
                    Text("\(result.counts.recipients ?? 0) recipient records · \(result.counts.ignoredRecipients ?? 0) ignored")
                    Text("\(result.counts.missingNameOrPhone ?? 0) missing a name or valid phone · \(result.counts.withoutDirectChat ?? 0) without a direct chat")
                    if let skipped = result.counts.skippedLines, skipped > 0 { Text("\(skipped) unreadable lines") }
                } else {
                    let matches = result.contacts.filter { keys.plan($0, source: source).existing }.count
                    let missing = result.counts.missingName ?? 0
                    let invalid = result.counts.invalidPhone ?? 0
                    Text("\(count) \(count == 1 ? "person" : "people") with a number · \(result.counts.noPhone ?? 0) ignored without a number · \(invalid) invalid \(invalid == 1 ? "number" : "numbers")")
                    Text("\(matches) already added" + (missing > 0 ? " · \(missing) missing a name" : ""))
                }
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
                        let plan = keys.plan(contact, source: source)
                        let added = plan.alreadyComplete
                        let details = [
                            source == .signal ? (contact.lastMessageDate.map { "Last message \($0)" } ?? "No messages") : nil,
                            plan.existing ? "Already added" : nil,
                            !plan.updates.isEmpty ? "Add Telegram link" : nil,
                        ].compactMap { $0 }.joined(separator: " · ")
                        Button {
                            if selected.contains(contact.id) { selected.remove(contact.id) }
                            else { selected.insert(contact.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 11) {
                                square(checked: added || selected.contains(contact.id))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(contact.name).font(.lexend(16, .bold))
                                    Text(contact.phones.joined(separator: " · "))
                                    if !details.isEmpty {
                                        Text(details).font(.lexend(13)).foregroundStyle(theme.muted)
                                    }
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
                    let added = save(chosen, source: source)
                    clear()
                    saved = added
                }
                .disabled(chosen.isEmpty)
                .opacity(chosen.isEmpty ? 0.5 : 1)
                .accessibilityIdentifier("signal-save")
            }
        }
    }

    private func save(_ chosen: [ImportedContact], source: ContactImportSource) -> Int {
        var imported = 0
        var index = ImportedContactIndex(model.state.contacts)
        func accounts(_ links: [String]) -> [LinkedAccount] {
            links.compactMap { link in
                ContactLinks.parse(link)?.linkedAccount(id: UUID().uuidString.lowercased(),
                                                        addedAt: ContactBook.isoNow(), via: "typed")
            }
        }
        for contact in chosen {
            let plan = index.plan(contact, source: source)
            if plan.alreadyComplete { continue }
            if plan.existing {
                let grouped = Dictionary(grouping: plan.updates, by: \.owner)
                for (id, updates) in grouped {
                    guard let owner = model.savedContact(id) else { continue }
                    var draft = ContactDraft(contact: owner)
                    let links = accounts(updates.map(\.link))
                    draft.accounts += links
                    if draft.phone.isEmpty { draft.phone = links.first?.phone ?? "" }
                    index.insert(model.saveContact(draft, id: id))
                }
            } else {
                var draft = ContactDraft()
                draft.name = contact.name
                draft.importSource = source.rawValue
                draft.phone = contact.id
                draft.notes = contact.lastMessageDate.map { "Last contact on Signal: \($0)" }
                draft.accounts = accounts(contact.links)
                index.insert(model.saveContact(draft, id: nil))
            }
            imported += 1
        }
        return imported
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
        guard let source else { return }
        clear()
        progress = 0
        let current = runID
        task = Task.detached(priority: .userInitiated) {
            do {
                let parsed = try await ContactExport.read(url, source: source) { amount in
                    await MainActor.run { if runID == current { progress = amount } }
                }
                await MainActor.run {
                    guard runID == current else { return }
                    progress = nil
                    result = parsed
                    task = nil
                }
            } catch {
                let text = (error as? ContactImportError)?.text ?? ContactImportError.failed.text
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

private struct ImportedContactIndex {
    struct Update {
        let owner: String
        let link: String
    }

    struct Plan {
        let existing: Bool
        let updates: [Update]
        var alreadyComplete: Bool { existing && updates.isEmpty }
    }

    var owners: [String: String] = [:]
    var telegram: [String: Set<String>] = [:]

    init(_ contacts: [SavedContact]) {
        for contact in contacts { insert(contact) }
    }

    mutating func insert(_ contact: SavedContact) {
        func addPhone(_ phone: String?) {
            guard let phone else { return }
            let number = Self.digits(phone)
            if !number.isEmpty && owners[number] == nil { owners[number] = contact.id }
        }
        addPhone(contact.phone)
        var links = Set<String>()
        for account in contact.accounts ?? [] {
            addPhone(account.phone)
            guard account.platform == .signal || account.platform == .telegram else { continue }
            let link = ContactLinks.parse(account.href ?? account.raw)
            addPhone(link?.phone)
            if account.platform == .telegram, let number = link?.phone ?? account.phone {
                links.insert(Self.digits(number))
            }
        }
        telegram[contact.id] = links
    }

    func plan(_ contact: ImportedContact, source: ContactImportSource) -> Plan {
        let matches = contact.phones.map { owners[Self.digits($0)] }
        guard let fallback = matches.compactMap({ $0 }).first else { return Plan(existing: false, updates: []) }
        guard source == .telegram else { return Plan(existing: true, updates: []) }
        let updates = contact.links.enumerated().compactMap { index, link -> Update? in
            let owner = matches[index] ?? fallback
            if telegram[owner]?.contains(Self.digits(contact.phones[index])) == true { return nil }
            return Update(owner: owner, link: link)
        }
        return Plan(existing: true, updates: updates)
    }

    private static func digits(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber })
    }
}
