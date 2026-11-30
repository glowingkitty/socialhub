// Interests on screen (docs/specs/interests.md): the chip row on a profile's About me (shared
// ones highlighted, your own private ones with a lock, "N interests in common"), the picker
// (count line, selected chips with Public/Private and remove, legend, search with “matches
// …” results, category row and its options, "Add “…” as your own tag" with the guidelines
// check), the editor that saves it, the optional signup step, and the Interests group of the
// People/Events/Spaces filter panels. Everything is compared on this device only.
//
// Web counterparts: frontend/src/lib/components/InterestChips.tsx, InterestChips.css,
// InterestPicker.tsx, InterestPicker.css, InterestFilter.tsx, InterestsEditor.tsx,
// InterestsEditor.css, ProfileInterestsStep.tsx, ProfileInterestsStep.css, InterestGlyphs.tsx,
// FilterPanel.css (.interest-options)
import SwiftUI
import SocialHubKit

// MARK: Glyphs

/// Small original line glyphs for visibility (lock = private, globe = public), web InterestGlyphs.
struct InterestGlyph: View {
    enum Kind { case lock, globe }
    let kind: Kind
    var size: CGFloat = 11

    var body: some View {
        Canvas { context, canvas in
            let scale = canvas.width / 24
            let transform = CGAffineTransform(scaleX: scale, y: scale)
            var path = Path()
            switch kind {
            case .lock:
                path.addRoundedRect(in: CGRect(x: 5, y: 11, width: 14, height: 10), cornerSize: CGSize(width: 2, height: 2))
                path.move(to: CGPoint(x: 8, y: 11))
                path.addLine(to: CGPoint(x: 8, y: 8))
                path.addArc(tangent1End: CGPoint(x: 8, y: 4), tangent2End: CGPoint(x: 12, y: 4), radius: 4)
                path.addArc(tangent1End: CGPoint(x: 16, y: 4), tangent2End: CGPoint(x: 16, y: 8), radius: 4)
                path.addLine(to: CGPoint(x: 16, y: 11))
            case .globe:
                path.addEllipse(in: CGRect(x: 3, y: 3, width: 18, height: 18))
                path.move(to: CGPoint(x: 3, y: 12))
                path.addLine(to: CGPoint(x: 21, y: 12))
                path.addEllipse(in: CGRect(x: 8.2, y: 3, width: 7.6, height: 18))
            }
            context.stroke(path.applying(transform), with: .foreground,
                           style: StrokeStyle(lineWidth: (kind == .lock ? 2.6 : 2.2) * scale, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: Profile chips

/// A profile's interests as one row of chips (web InterestChips): shared ones in the accent pill
/// ("you both like this"), your own private ones with a lock; nothing is "shared" on your own.
struct InterestChipsView: View {
    @Environment(\.theme) private var theme
    let items: [VisibleInterest]
    let mine: Set<String>
    var own = false

    private var sharedCount: Int { own ? 0 : items.filter { Interests.isShared($0.key, mine) }.count }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(items, id: \.key) { item in chip(item) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Interests")
                .accessibilityIdentifier("interest-chips")
                if sharedCount > 0 {
                    HStack(spacing: 7) {
                        Circle().fill(theme.accent).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(sharedCount == 1 ? "1 interest in common" : "\(sharedCount) interests in common")
                            .font(.lexend(12.8))
                            .foregroundStyle(theme.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("interests-in-common")
                }
            }
        }
    }

    private func chip(_ item: VisibleInterest) -> some View {
        let both = !own && Interests.isShared(item.key, mine)
        let locked = own && item.isPrivate
        let label = Interests.label(item.key)
        return HStack(spacing: 5) {
            if locked { InterestGlyph(kind: .lock) }
            Text(label)
        }
        .font(.lexend(12, both ? .semibold : .regular))
        .foregroundStyle(both ? theme.accent : locked ? theme.muted : theme.ink)
        .padding(.vertical, 7).padding(.horizontal, 12)
        .background(Capsule().fill(both ? theme.accentSoft : theme.surfaceSoft))
        .overlay(Capsule().strokeBorder(both ? theme.accent.opacity(0.45) : theme.line, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + (both ? ", you both like this" : "") + (locked ? ", private: only people you’ve met see it" : ""))
        .accessibilityValue(both ? "shared" : locked ? "private" : "")
        .accessibilityIdentifier("interest-chip-\(item.key)")
    }
}

// MARK: Filter group

/// The Interests group inside an existing filter panel (People, Events, Spaces; web
/// InterestFilter): any selected interest matches; options you have too carry a small dot.
struct InterestFilterGroup: View {
    let options: [String]
    @Binding var selected: [String]
    let mine: Set<String>

    var body: some View {
        if !options.isEmpty {
            FilterOptionGroup(legend: "Interests", note: "Match any selected interest.") {
                ForEach(options, id: \.self) { key in
                    InterestFilterTag(key: key, selected: selected.contains { Interests.matchKey($0) == Interests.matchKey(key) },
                                      shared: Interests.isShared(key, mine)) {
                        selected = Interests.toggle(key, in: selected)
                    }
                }
            }
            .accessibilityIdentifier("interest-filter")
        }
    }
}

/// FilterTag with the shared dot (web `.interest-options label[data-shared] > span::before`).
private struct InterestFilterTag: View {
    @Environment(\.theme) private var theme
    let key: String
    let selected: Bool
    let shared: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if shared { Circle().fill(theme.accent).frame(width: 7, height: 7) }
                Text(Interests.label(key))
            }
            .font(.lexend(12.8))
            .foregroundStyle(selected ? theme.accent : theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Capsule().fill(selected ? theme.accentSoft : theme.surfaceSoft))
            .overlay(Capsule().strokeBorder(selected ? theme.accent : theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(Interests.label(key) + (shared ? ", also yours" : ""))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("interest-\(key)")
    }
}

// MARK: Picker

/// Pick interests (web InterestPicker): search the curated list (labels and synonyms:
/// "bouldering" finds Climbing), browse by category, choose public or private for each, and add
/// up to five own tags, each checked against the community guidelines before it is added.
/// `gathering`: curated tags of an event or space (no visibility, no own tags, at most five).
struct InterestPickerView: View {
    @Environment(\.theme) private var theme
    @Binding var value: [OwnInterest]
    var gathering = false
    /// Public interests need an account; a guest's interests are private only.
    var allowPublic = true
    /// Runs before an own tag is added, or before one becomes public.
    var checkTag: (@MainActor (String, InterestVisibility) async throws -> TagCheck)?
    var initialQuery = ""

    @State private var query = ""
    @State private var category = ""
    @State private var busy = ""
    @State private var message: (text: String, alert: Bool)?
    @State private var started = false

    private var curatedCount: Int { value.filter { !Interests.isCustom($0.key) }.count }
    private var customCount: Int { value.count - curatedCount }
    private var limit: Int { gathering ? Interests.maxGatheringInterests : Interests.maxInterests }
    private var selectedKeys: Set<String> { Set(value.map { Interests.matchKey($0.key) }) }
    private var defaultVisibility: InterestVisibility { gathering || allowPublic ? .public : .private }
    private var trimmed: String { Interests.normalizeTag(query) }
    private var results: [InterestMatch] { Interests.search(trimmed) }
    private var exact: String? { trimmed.isEmpty ? nil : Interests.curatedFor(trimmed) }
    private var canAddCustom: Bool {
        !gathering && checkTag != nil && !trimmed.isEmpty && exact == nil
            && !value.contains { Interests.isCustom($0.key) && Interests.matchKey($0.key) == Interests.matchKey(Interests.customKey(trimmed)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(gathering ? "\(value.count) of \(limit) interests"
                 : "\(curatedCount) of \(Interests.maxInterests) interests · \(customCount) of \(Interests.maxCustomTags) own tags")
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("interest-count")
            if value.isEmpty {
                Text(gathering ? "No interests yet." : "No interests yet. Pick a few so people can find what you have in common.")
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(value, id: \.key) { item in selectedChip(item) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(gathering ? "Chosen interests" : "Your interests")
                .accessibilityIdentifier("interest-selected")
            }
            if !gathering {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) { InterestGlyph(kind: .globe); Text("Public: on your public profile, for everyone.") }
                    HStack(spacing: 6) { InterestGlyph(kind: .lock); Text("Private: end-to-end encrypted, only for people you’ve met.") }
                }
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
                .accessibilityElement(children: .combine)
            }
            search
            Text(message?.text ?? " ")
                .font(.lexend(12.8, message?.alert == true ? .semibold : .regular))
                .foregroundStyle(message?.alert == true ? alertColor : theme.muted)
                .frame(minHeight: 16, alignment: .leading)
                .accessibilityLabel(message?.text ?? "")
                .accessibilityAddTraits(message?.alert == true ? .isStaticText : [])
                .accessibilityIdentifier(message?.alert == true ? "interest-alert" : "interest-status")
            if trimmed.isEmpty { browse } else { matches }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            guard !started else { return }
            started = true
            query = initialQuery
            category = Interests.categories().first.map { $0.id } ?? ""
        }
    }

    private var alertColor: Color { theme.isDark ? .hex(0xf0a49a) : .hex(0xa52a2a) }

    private func selectedChip(_ item: OwnInterest) -> some View {
        let label = Interests.label(item.key)
        let isPublic = item.visibility == .public
        return HStack(spacing: 4) {
            HStack(spacing: 0) {
                Text(label)
                if Interests.isCustom(item.key) { Text(" · your tag").font(.lexend(11.2)).foregroundStyle(theme.muted) }
            }
            .font(.lexend(12.8))
            .padding(.leading, 8)
            if !gathering {
                Button {
                    Task { await setVisibility(item, isPublic ? .private : .public) }
                } label: {
                    HStack(spacing: 4) {
                        InterestGlyph(kind: isPublic ? .globe : .lock)
                        Text(busy == item.key ? "Checking…" : isPublic ? "Public" : "Private")
                    }
                    .font(.lexend(11.5))
                    .foregroundStyle(isPublic ? theme.ink : theme.muted)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(Capsule().fill(theme.surface))
                    .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 2)
                }
                .buttonStyle(.pressable)
                .disabled(!busy.isEmpty || (!isPublic && !allowPublic))
                .accessibilityLabel("\(label): \(isPublic ? "public" : "private"). Make it \(isPublic ? "private" : "public")")
                .accessibilityHint(!allowPublic ? "Public interests need an account" : "")
                .accessibilityIdentifier("interest-visibility-\(item.key)")
            }
            Button {
                value.removeAll { $0.key == item.key }
                message = ("\(label) removed.", false)
            } label: {
                Text("×").font(.lexend(16)).foregroundStyle(theme.ink)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(theme.surface))
                    .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 2)
            }
            .buttonStyle(.pressable)
            .disabled(!busy.isEmpty)
            .accessibilityLabel("Remove \(label)")
            .accessibilityIdentifier("interest-remove-\(item.key)")
        }
        .foregroundStyle(theme.accent)
        .padding(4)
        .background(Capsule().fill(theme.accentSoft))
        .accessibilityElement(children: .contain)
        .accessibilityValue(gathering ? "" : item.visibility.rawValue)
        .accessibilityIdentifier("interest-selected-\(item.key)")
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Search interests").font(.lexend(14.4)).foregroundStyle(theme.ink).accessibilityHidden(true)
            TextField("", text: Binding(get: { query }, set: { query = String($0.prefix(60)); message = nil }),
                      prompt: Text(gathering ? "Search, e.g. cycling" : "Search, e.g. bouldering").foregroundStyle(theme.muted))
                .textFieldStyle(.plain)
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.done)
                .onSubmit(submit)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel("Search interests")
                .accessibilityIdentifier("interest-search")
        }
    }

    private var browse: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Interests.categories().map { $0.id }, id: \.self) { id in
                        Button { category = id } label: {
                            Text(Interests.categoryLabel(id))
                                .font(.lexend(12.5))
                                .foregroundStyle(category == id ? theme.inverse : theme.ink)
                                .padding(.vertical, 8).padding(.horizontal, 13)
                                .background(Capsule().fill(category == id ? theme.accent : theme.surfaceSoft))
                                .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 2)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(category == id ? [.isButton, .isSelected] : .isButton)
                        .accessibilityIdentifier("interest-category-\(id)")
                    }
                }
                .padding(.horizontal, 2).padding(.top, 2).padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Interest categories")
            FlowLayout(spacing: 8) {
                ForEach(Interests.categoryInterests(category), id: \.self) { key in option(key, via: nil) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Interests.categoryLabel(category))
        }
    }

    private var matches: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 8) {
                ForEach(results, id: \.id) { match in option(match.id, via: match.via) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Interests matching “\(trimmed)”")
            if results.isEmpty && !canAddCustom {
                Text("No interest matches “\(trimmed)”.").font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            if canAddCustom {
                let full = customCount >= Interests.maxCustomTags
                Button { Task { await addCustom() } } label: {
                    Text(busy == trimmed ? "Checking…" : "Add “\(trimmed)” as your own tag")
                        .font(.lexend(14.4, .medium))
                        .foregroundStyle(theme.ink)
                        .padding(.vertical, 11).padding(.horizontal, 19)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.page))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                        .opacity(full || !busy.isEmpty ? 0.5 : 1)
                }
                .buttonStyle(.pressable)
                .disabled(full || !busy.isEmpty)
                .accessibilityLabel("Add “\(trimmed)” as your own tag")
                .accessibilityIdentifier("interest-add-custom")
                Text(full ? "You already have \(Interests.maxCustomTags) own tags. Remove one to add another."
                     : "Your own tags are checked against the community guidelines before they’re added, and start private.")
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("interest-hint")
            }
        }
    }

    private func option(_ key: String, via: String?) -> some View {
        let on = selectedKeys.contains(Interests.matchKey(key))
        let label = Interests.label(key)
        return Button { toggle(key) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.lexend(12.8))
                if let via { Text("matches “\(via)”").font(.lexend(10.9)).foregroundStyle(theme.muted) }
            }
            .foregroundStyle(on ? theme.accent : theme.ink)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 8).padding(.horizontal, 13)
            .background(Capsule().fill(on ? theme.accentSoft : theme.page))
            .overlay(Capsule().strokeBorder(on ? theme.accent.opacity(0.45) : theme.line, lineWidth: 1))
            .shadow(color: theme.buttonShadow, radius: 1, x: 0, y: 2)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(via.map { "\(label) matches “\($0)”" } ?? label)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("interest-option-\(key)")
    }

    // MARK: Actions

    private func submit() {
        if let first = results.first, exact != nil || !canAddCustom { toggle(first.id) }
        else if canAddCustom && busy.isEmpty { Task { await addCustom() } }
    }

    private func toggle(_ key: String) {
        message = nil
        if selectedKeys.contains(Interests.matchKey(key)) {
            value.removeAll { Interests.matchKey($0.key) == Interests.matchKey(key) }
            return
        }
        if gathering && value.count >= limit {
            message = ("You can add up to \(limit) interests.", true)
            return
        }
        let next = Interests.add(value, key: key, visibility: defaultVisibility)
        if let problem = next.problem {
            message = (problem, true)
        } else {
            value = next.list
            message = ("\(Interests.label(key)) added.", false)
        }
    }

    private func addCustom() async {
        let tag = trimmed
        let problem = Interests.tagProblem(tag)
        guard problem.isEmpty else { message = (problem, true); return }
        guard customCount < Interests.maxCustomTags else {
            message = ("You can add up to \(Interests.maxCustomTags) of your own tags.", true)
            return
        }
        guard let checkTag else { return }
        // Your own tags start private: only people you've met see them until you make one public.
        busy = tag
        message = ("Checking your tag…", false)
        defer { busy = "" }
        do {
            switch try await checkTag(tag, .private) {
            case .rejected(let reason, _):
                message = (reason, true)
            case .ok(let curated, let checked):
                let key = curated ?? Interests.customKey(checked ?? tag)
                let next = Interests.add(value, key: key, visibility: curated != nil ? defaultVisibility : .private)
                if let problem = next.problem { message = (problem, true); return }
                value = next.list
                query = ""
                message = ("\(Interests.label(key)) added\(curated != nil ? "" : " as your own tag").", false)
            }
        } catch {
            message = (Interests.errorText(error, fallback: "Your tag couldn’t be checked. Try again."), true)
        }
    }

    private func setVisibility(_ item: OwnInterest, _ visibility: InterestVisibility) async {
        message = nil
        if visibility == .public, Interests.isCustom(item.key), let checkTag {
            // Making your own tag public checks it again for public use (repeated rejections can count against the account; see Settings → Moderation status).
            busy = item.key
            defer { busy = "" }
            do {
                if case .rejected(let reason, _) = try await checkTag(Interests.customText(item.key), .public) {
                    message = (reason, true)
                    return
                }
            } catch {
                message = (Interests.errorText(error, fallback: "Your tag couldn’t be checked. Try again."), true)
                return
            }
        }
        value = value.map { $0.key == item.key ? OwnInterest(key: $0.key, visibility: visibility) : $0 }
        message = ("\(Interests.label(item.key)) is now \(visibility == .public ? "public" : "private: only people you’ve met see it").", false)
    }
}

// MARK: Editor and signup step

/// Edit profile → Interests (web InterestsEditor): pick, choose public or private, then save.
struct InterestsEditorView<Extra: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var saveLabel = "Save interests"
    var showsHeading = true
    var onSaved: () -> Void = {}
    @ViewBuilder var extra: () -> Extra

    @State private var draft: [OwnInterest] = []
    @State private var loaded = false
    @State private var note = ""
    @State private var error = false
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsHeading {
                Text("Interests").font(.lexend(16, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            }
            InterestPickerView(value: Binding(get: { draft }, set: { draft = $0; note = ""; error = false }),
                               allowPublic: model.interestsPublicAllowed,
                               checkTag: { tag, visibility in try await model.checkInterestTag(tag, visibility: visibility) })
            if !note.isEmpty {
                Text(note)
                    .font(.lexend(12.8, error ? .semibold : .regular))
                    .foregroundStyle(error ? Color.hex(0xa52a2a) : theme.muted)
                    .accessibilityIdentifier(error ? "interests-save-error" : "interests-save-note")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                extra()
                ProfileButton(title: saveLabel, kind: .primary, identifier: "interests-save") { Task { await save() } }
                    .disabled(saving)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = Interests.ownInterests(model.ownPerson)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("interests-editor")
    }

    private func save() async {
        saving = true
        note = "Saving…"
        error = false
        defer { saving = false }
        do {
            try await model.saveInterests(draft)
            note = "Interests saved."
            onSaved()
        } catch {
            note = Interests.errorText(error, fallback: CoreErrors.fallback)
            self.error = true
        }
    }
}

extension InterestsEditorView where Extra == EmptyView {
    init(saveLabel: String = "Save interests", showsHeading: Bool = true, onSaved: @escaping () -> Void = {}) {
        self.init(saveLabel: saveLabel, showsHeading: showsHeading, onSaved: onSaved, extra: { EmptyView() })
    }
}

/// The optional interests step right after signup (web ProfileInterestsStep): skip, or pick a
/// few and save. "Step 3 of 3" after the photo steps; "Optional" on its own.
struct ProfileInterestsStepView: View {
    @Environment(\.theme) private var theme
    var step: (index: Int, total: Int)?
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(step.map { "Step \($0.index) of \($0.total) · optional" } ?? "Optional")
                .font(.lexend(12.5, .medium))
                .kerning(0.25)
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("profile-interests-progress")
            Text("What are you into?")
                .font(.lexend(21.6, .semibold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("profile-interests-title")
            Text("Pick a few interests so people can see what you have in common. Choose for each one whether everyone or only people you’ve met see it.")
                .font(.lexend(14.7))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            InterestsEditorView(saveLabel: "Save and finish", showsHeading: false, onSaved: onDone) {
                ProfileButton(title: "Skip and finish", kind: .outline, identifier: "profile-interests-skip", action: onDone)
            }
            Text("You can change them any time in Edit profile.")
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-interests-step")
    }
}

/// The step in the compact sheet: live after the photo steps of a new signup (step 3 of 3), or
/// the fixture demo's own step (web ProfilePage demo signup: "Optional").
struct SignupInterestsSheet: View {
    var step: (index: Int, total: Int)?
    let close: () -> Void

    var body: some View {
        CompactSheet(label: "What are you into?", maxWidth: 520, onClose: close) {
            ProfileInterestsStepView(step: step, onDone: close)
        }
        .accessibilityIdentifier("profile-interests-sheet")
    }
}
