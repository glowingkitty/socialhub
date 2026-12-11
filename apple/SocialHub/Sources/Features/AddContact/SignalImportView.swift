// Web counterparts: frontend/src/lib/components/SignalImport.tsx and frontend/src/lib/pages/SignalImportPage.tsx.
import SwiftUI
import UniformTypeIdentifiers
import SocialHubKit

struct SignalImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var onboarding = false
    let onClose: () -> Void

    @State private var screenshot = false
    @State private var source: ContactImportSource?
    @State private var result: ContactImportResult?
    @State private var progress: Double?
    @State private var task: Task<Void, Never>?
    @State private var runID = UUID()
    @State private var picking = false
    @State private var error = ""
    @State private var selected: Set<String> = []
    @State private var filter = ""
    @State private var country = ""
    @State private var saved: Outcome?
    @State private var saving = false

    private struct Outcome {
        let created: Int
        let updated: Int
    }

    private var countryCode: UInt16? {
        let text = country.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return 0 }
        let digits = text.hasPrefix("+") ? String(text.dropFirst()) : text
        guard (1...3).contains(digits.count), digits.first != "0",
              digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return UInt16(digits)
    }

    var body: some View {
        if screenshot {
            ProfileScreenshotImportView(onboarding: onboarding, onBack: { screenshot = false }, onClose: onClose)
        } else {
            exportFlow
        }
    }

    private var exportFlow: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        if let source { Text(source.title).font(.lexend(14)).foregroundStyle(theme.muted) }
                        Text(saved != nil ? L10n.AddContact.importComplete : result != nil ? L10n.AddContact.reviewContacts :
                            source.map { L10n.AddContact.importFrom(source: $0.title) } ?? L10n.AddContact.addYourPeople)
                            .font(.lexend(28, .bold)).accessibilityAddTraits(.isHeader)
                    }
                    Spacer()
                    action(saved != nil ? L10n.Common.done : onboarding ? L10n.Interests.skipForNow : L10n.Common.close) { clear(); onClose() }
                        .disabled(saving)
                }
                if let source {
                    if let saved {
                        let total = saved.created + saved.updated
                        Text(source == .signal && saved.updated == 0 ? L10n.AddContact.importDoneAdded(count: total) : L10n.AddContact.importDoneImported(count: total))
                        if source == .addressBook {
                            Text(L10n.AddContact.contactsBookSummary(created: saved.created, updated: saved.updated))
                        } else if source == .telegram || saved.updated > 0 {
                            Text([L10n.AddContact.importNewCount(count: saved.created), L10n.AddContact.importAddedToExisting(count: saved.updated, source: source.title)].joined(separator: " · "))
                        }
                    } else if let result {
                        review(result, source: source)
                    } else if let progress {
                        Text(source == .addressBook ? L10n.AddContact.contactsBookProgress : L10n.AddContact.readingExport(source: source.title))
                        ProgressView(value: progress).tint(theme.accent).accessibilityLabel(L10n.AddContact.readingExport(source: source.title))
                        action("Cancel", perform: clear)
                    } else if source == .addressBook {
                        Text(L10n.AddContact.contactsBookHint)
                            .foregroundStyle(theme.muted)
                        action(L10n.AddContact.contactsBookRead, primary: true, perform: startAddressBook)
                    } else {
                        introduction(source)
                    }
                    action(L10n.AddContact.changeSource) { clear(); country = ""; self.source = nil }
                        .disabled(saving)
                } else {
                    Text(L10n.AddContact.importPickSource)
                        .foregroundStyle(theme.muted)
                    sourceButton(.addressBook, detail: L10n.AddContact.contactsBookDetail)
                    sourceButton(.signal, detail: L10n.AddContact.importSignalSource)
                    sourceButton(.telegram, detail: L10n.AddContact.importTelegramSource)
                    sourceRow(title: L10n.AddContact.importScreenshotTitle, detail: L10n.AddContact.importScreenshotSource) {
                        screenshot = true
                    } icon: {
                        PlatformIconView(.instagram)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.AddContact.importPrivate).font(.lexend(14, .bold))
                        Text(L10n.AddContact.importPrivateBody)
                            .font(.lexend(14)).foregroundStyle(theme.muted)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.line))
                }
                if !error.isEmpty { Text(error).font(.lexend(14, .bold)) }
            }
            .font(.lexend(16))
            .foregroundStyle(theme.ink)
            .padding(21)
            .frame(maxWidth: 672, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.page.ignoresSafeArea())
        .accessibilityIdentifier("signal-import")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .html, UTType(filenameExtension: "jsonl") ?? .data] + (source == .signal ? [.folder] : [])) { reply in
            if case .success(let url) = reply { start(url) }
        }
        .onDisappear(perform: clear)
    }

    private func sourceButton(_ source: ContactImportSource, detail: String) -> some View {
        sourceRow(title: source.title, detail: detail) {
            self.source = source
        } icon: {
            if source == .addressBook {
                Image(systemName: "person.crop.rectangle")
                    .foregroundStyle(theme.ink)
                    .frame(width: 46, height: 46)
                    .background(theme.surfaceStrong, in: Circle())
            } else {
                PlatformIconView(source == .signal ? .signal : .telegram, size: 46)
            }
        }
    }

    private func sourceRow<Icon: View>(title: String, detail: String, perform: @escaping () -> Void,
                                       @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: perform) {
            HStack(spacing: 14) {
                icon()
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    Text(detail).font(.lexend(13)).foregroundStyle(theme.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.muted)
            }
            .padding(14)
            .frame(minHeight: 82)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.line))
            .shadow(color: theme.buttonShadow, radius: 2, x: 0, y: 2)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }

    private func introduction(_ source: ContactImportSource) -> some View {
        Group {
            Text(L10n.AddContact.importLocalOnly)
            if source == .signal {
                RichText(L10n.AddContact.importSignalHowTo)
            } else {
                RichText(L10n.AddContact.importTelegramHowTo)
                Text(L10n.AddContact.importTelegramSkipped)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.AddContact.callingCodeLabel)
                TextField("+49", text: $country)
                    .padding(10)
                    .frame(maxWidth: 128)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line))
                    .accessibilityLabel(L10n.AddContact.callingCodeLabel)
                    .accessibilityIdentifier("import-country-code")
                Text(L10n.AddContact.callingCodeHint)
                    .font(.lexend(13)).foregroundStyle(theme.muted)
            }
            VStack(alignment: .leading, spacing: 8) {
#if os(macOS)
                Text(L10n.AddContact.dropFile(file: source.filename))
#else
                Text(L10n.AddContact.selectFile(file: source.filename))
#endif
                action(source == .signal ? L10n.AddContact.chooseFileOrFolder : L10n.AddContact.chooseFile, primary: true) { picking = true }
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
            action(L10n.AddContact.trySample) {
                guard let url = Bundle.main.url(forResource: source.sample, withExtension: source.fileExtension) else {
                    error = L10n.AddContact.sampleOpenFailed
                    return
                }
                country = ""
                start(url)
            }
            .accessibilityIdentifier("signal-sample")
        }
    }

    private func review(_ result: ContactImportResult, source: ContactImportSource) -> some View {
        let keys = ImportedContactIndex(model.state.contacts, countryCode: countryCode ?? 0)
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = result.contacts.filter { contact in
            query.isEmpty || contact.name.localizedCaseInsensitiveContains(query) ||
            contact.phones.contains { $0.contains(query) } || contact.emails.contains { $0.localizedCaseInsensitiveContains(query) }
        }
        let available = visible.filter { keys.plan($0, source: source).selectable }.map(\.id)
        let all = !available.isEmpty && available.allSatisfy(selected.contains)
        let chosen = result.contacts.filter { selected.contains($0.id) && keys.plan($0, source: source).selectable }
        let count = result.counts.contacts
        let plans = result.contacts.map { keys.plan($0, source: source) }
        let newCount = plans.filter { !$0.existing && !$0.conflict }.count
        let updateCount = plans.filter { $0.hasUpdates }.count
        let alreadyAdded = plans.filter(\.alreadyComplete).count
        let conflicts = plans.filter(\.conflict).count
        return Group {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.AddContact.importFound(count: count)).font(.lexend(16, .bold))
                if source == .signal {
                    Text(L10n.AddContact.importRecipients(records: L10nFormat.number(result.counts.recipients ?? 0), ignored: L10nFormat.number(result.counts.ignoredRecipients ?? 0)))
                    Text(L10n.AddContact.importMissingNameOrPhone(missing: L10nFormat.number(result.counts.missingNameOrPhone ?? 0), noChat: L10nFormat.number(result.counts.withoutDirectChat ?? 0)))
                    if let skipped = result.counts.skippedLines, skipped > 0 { Text(L10n.AddContact.importUnreadableLines(count: L10nFormat.number(skipped))) }
                } else if source == .telegram {
                    let missing = result.counts.missingName ?? 0
                    let invalid = result.counts.invalidPhone ?? 0
                    Text(verbatim: [L10n.AddContact.importWithNumber(count: count), L10n.AddContact.importNoNumber(count: String(result.counts.noPhone ?? 0)), L10n.AddContact.importInvalidNumbers(count: invalid)].joined(separator: " · "))
                    if missing > 0 { Text(L10n.AddContact.importMissingName(count: String(missing))) }
                }
                Text(L10n.AddContact.importReview(new: L10nFormat.number(newCount), update: L10nFormat.number(updateCount), added: L10nFormat.number(alreadyAdded)))
                if conflicts > 0 {
                    Text(L10n.AddContact.importConflicts(count: conflicts))
                }
            }
            .font(.lexend(13))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.surfaceSoft))
            if !result.contacts.isEmpty {
                TextField(source == .addressBook ? L10n.AddContact.contactsBookSearch : L10n.AddContact.searchNameOrNumber, text: $filter)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line))
                    .accessibilityIdentifier("signal-search")
                checkbox(query.isEmpty ? L10n.AddContact.selectAll : L10n.AddContact.selectAllMatches, checked: all, disabled: available.isEmpty) {
                    if all { selected.subtract(available) } else { selected.formUnion(available) }
                }
                .accessibilityIdentifier("signal-select-all")
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(visible) { contact in
                        let plan = keys.plan(contact, source: source)
                        let added = plan.alreadyComplete
                        let details = [
                            source == .signal ? (contact.lastMessageDate.map { L10n.AddContact.lastMessage(date: $0) } ?? L10n.AddContact.noMessages) : nil,
                            added ? L10n.AddContact.alreadyAdded : nil,
                            plan.conflict ? L10n.AddContact.importConflict : nil,
                            plan.hasUpdates ? (source == .addressBook ? L10n.AddContact.contactsBookUpdate : L10n.AddContact.existingAddLink(source: source.title)) : nil,
                        ].compactMap { $0 }.joined(separator: " · ")
                        Button {
                            if selected.contains(contact.id) { selected.remove(contact.id) }
                            else { selected.insert(contact.id) }
                        } label: {
                            HStack(alignment: .center, spacing: 11) {
                                square(checked: added || selected.contains(contact.id))
                                if let image = PlatformImage.image(contact.photo) {
                                    image.resizable().scaledToFill().frame(width: 42, height: 42).clipShape(Circle())
                                        .accessibilityHidden(true)
                                } else {
                                    Text(ContactBook.initials(contact.name)).font(.lexend(13, .bold))
                                        .frame(width: 42, height: 42).background(theme.accent.opacity(0.18), in: Circle())
                                        .accessibilityHidden(true)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(contact.name).font(.lexend(16, .bold))
                                    Text((contact.phones + contact.emails).joined(separator: " · "))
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
                        .disabled(!plan.selectable || saving)
                        Divider()
                    }
                }
                if visible.isEmpty { Text(L10n.AddContact.noMatches) }
            }
            HStack {
                action(source == .addressBook ? L10n.AddContact.contactsBookReadAgain : L10n.AddContact.chooseAnotherFile, perform: clear)
                    .disabled(saving)
                Spacer(minLength: 4)
                action(L10n.AddContact.importSelected(count: L10nFormat.number(chosen.count)), primary: true) {
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            let added = try await save(chosen, source: source)
                            clear()
                            saved = added
                        } catch {
                            self.error = L10n.AddContact.importSaveFailed
                        }
                    }
                }
                .disabled(chosen.isEmpty || saving)
                .opacity(chosen.isEmpty ? 0.5 : 1)
                .accessibilityIdentifier("signal-save")
            }
        }
    }

    @MainActor
    private func save(_ chosen: [ImportedContact], source: ContactImportSource) async throws -> Outcome {
        var created = 0
        var updated = Set<String>()
        var index = ImportedContactIndex(model.state.contacts, countryCode: countryCode ?? 0)
        func accounts(_ links: [String]) -> [LinkedAccount] {
            links.compactMap { link in
                ContactLinks.parse(link)?.linkedAccount(id: UUID().uuidString.lowercased(),
                                                        addedAt: ContactBook.isoNow(), via: "typed")
            }
        }
        for contact in chosen {
            let plan = index.plan(contact, source: source)
            guard plan.selectable else { continue }
            let owner = plan.owner.flatMap { model.savedContact($0) }
            var draft = owner.map(ContactDraft.init(contact:)) ?? ContactDraft()
            if owner == nil {
                draft.name = contact.name
                draft.importSource = source.rawValue
                draft.phone = contact.id
                draft.notes = contact.lastMessageDate.map { L10n.AddContact.importNote(date: $0) }
                draft.accounts = accounts(contact.links)
                index.insert(model.saveContact(draft, id: nil))
                created += 1
            }
            let links = source == .addressBook ? plan.extraLinks : plan.links
            draft.accounts += accounts(links)
            if draft.phone.isEmpty, let phone = contact.phones.first { draft.phone = phone }
            if draft.email?.isEmpty != false, let email = contact.emails.first { draft.email = email }
            let photo = draft.photoId == nil ? contact.photo.flatMap(ContactPhotoImaging.prepared) : nil
            let saved = try await model.saveImportedContact(draft, existing: owner, photo: photo)
            index.insert(saved)
            if let owner { updated.insert(owner.id) } else { created += 1 }
        }
        return Outcome(created: created, updated: updated.count)
    }

    private func startAddressBook() {
        clear()
        progress = 0
        let current = runID
        task = Task.detached(priority: .userInitiated) {
            do {
                let contacts = try await DeviceContactImport.read()
                await MainActor.run {
                    guard runID == current else { return }
                    progress = nil
                    result = contacts
                    task = nil
                }
            } catch {
                let text = (error as? ContactImportError)?.text ?? L10n.AddContact.contactsBookReadFailed
                await MainActor.run {
                    guard runID == current else { return }
                    progress = nil
                    self.error = text
                    task = nil
                }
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
        guard let source else { return }
        clear()
        guard let countryCode else {
            error = L10n.AddContact.importCallingCodeInvalid
            return
        }
        progress = 0
        let current = runID
        task = Task.detached(priority: .userInitiated) {
            do {
                let parsed = try await ContactExport.read(url, source: source, countryCode: countryCode) { amount in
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
    struct Plan {
        var owner: String?
        var links: [String] = []
        var extraLinks: [String] = []
        var addDetails = false
        var conflict = false
        var existing: Bool { owner != nil }
        var hasUpdates: Bool { existing && (addDetails || !links.isEmpty || !extraLinks.isEmpty) }
        var alreadyComplete: Bool { existing && !hasUpdates }
        var selectable: Bool { !conflict && !alreadyComplete }
    }

    var owners: [String: Set<String>] = [:]
    var contacts: [String: SavedContact] = [:]
    let countryCode: UInt16

    init(_ contacts: [SavedContact], countryCode: UInt16) {
        self.countryCode = countryCode
        for contact in contacts { insert(contact) }
    }

    mutating func insert(_ contact: SavedContact) {
        contacts[contact.id] = contact
        func add(_ key: String) {
            if !key.isEmpty { owners[key, default: []].insert(contact.id) }
        }
        add(phoneKey(contact.phone))
        add(emailKey(contact.email))
        for account in contact.accounts ?? [] {
            add(phoneKey(account.phone ?? ContactLinks.parse(account.href ?? account.raw)?.phone ?? ""))
            let link = account.href ?? account.raw
            if link.hasPrefix("mailto:") { add(emailKey(String(link.dropFirst(7)))) }
            if link.hasPrefix("tel:") { add(phoneKey(String(link.dropFirst(4)))) }
        }
    }

    func plan(_ contact: ImportedContact, source: ContactImportSource) -> Plan {
        let keys = contact.phones.map(phoneKey) + contact.emails.map(emailKey)
        let matches = Set(keys.flatMap { owners[$0, default: []] })
        if matches.count > 1 {
            let allLinks = Set(matches.flatMap { contacts[$0]?.accounts ?? [] }.map { $0.href ?? $0.raw })
            if !contact.links.isEmpty, contact.links.allSatisfy(allLinks.contains) {
                return Plan(owner: matches.first)
            }
            return Plan(conflict: true)
        }
        let owner = matches.first.flatMap { contacts[$0] }
        let existing = owner?.accounts ?? []
        let haveLinks = Set(existing.compactMap { $0.href ?? $0.raw })
        if source != .addressBook {
            let missing = contact.links.filter { !haveLinks.contains($0) }
            return Plan(owner: owner?.id, links: missing)
        }
        let phone = owner?.phone ?? ""
        let email = owner?.email ?? ""
        let mainPhone = phone.isEmpty ? contact.phones.first ?? "" : phone
        let mainEmail = email.isEmpty ? contact.emails.first ?? "" : email
        let extraPhones = contact.phones.filter { phoneKey($0) != phoneKey(mainPhone) }
            .map { "tel:" + $0.replacingOccurrences(of: " ", with: "") }
        let extraEmails = contact.emails.filter { emailKey($0) != emailKey(mainEmail) }.map { "mailto:" + $0 }
        let links = Array(Set(extraPhones + extraEmails)).sorted().filter { !haveLinks.contains($0) }
        return Plan(owner: owner?.id, extraLinks: links,
                    addDetails: phone != mainPhone || email != mainEmail || (owner?.photoId == nil && contact.photo != nil))
    }

    private func emailKey(_ email: String) -> String {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? "" : "email:" + trimmed
    }

    private func phoneKey(_ phone: String) -> String {
        let text = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicit = text.hasPrefix("+")
        let rest = explicit ? text.dropFirst() : text[...]
        guard rest.allSatisfy({ ($0.isASCII && $0.isNumber) || "(). -".contains($0) }) else { return "" }
        let digits = String(rest.filter { $0.isASCII && $0.isNumber })
        if explicit { return digits }
        if digits.hasPrefix("00") { return String(digits.dropFirst(2)) }
        if countryCode != 0, digits.hasPrefix("0") { return "\(countryCode)\(digits.dropFirst())" } // i18n-ignore
        return digits
    }
}
