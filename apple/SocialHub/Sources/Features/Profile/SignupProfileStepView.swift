// The profile steps of signup (owner design, 23 Dec 2026), built on the real profile header
// (ProfileHeaderView), so you watch your own profile take shape. First the public version
// (username and public picture, "Step 1 of 5 · optional"), then the private one (the name you
// introduce yourself with, @username under it, and a photo of your face, "Step 2 of 5 · photo
// required"). Tapping the picture (or "Choose a photo") opens the system photo picker; the crop
// editor and check results use the full ProfileImagePickerView. The face step shows one short
// line with "How we protect it" behind a tap, and a quiet "I'd rather not" that opens the
// drawings (DrawnPictureSheet.swift, Lockdown mode). With lockdown on, name and photo are optional (docs/specs/lockdown.md
// LD-1, LD-2). iPhone says "phone", iPad and Mac "device".
//
// Web counterparts: frontend/src/lib/components/ProfilePhotosStep.tsx, ProfilePhotosStep.css,
// ProfilePhotosStep.preview.ts, frontend/src/lib/backend/AccountGate.tsx (SignupPhotoStep, SignupPhotos)
import PhotosUI
import SocialHubKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The private step's name field: required there, unless lockdown is on.
struct SignupNameInput {
    var name: Binding<String>
    var error: String
    var saving: Bool
}

/// One profile step (`.profile-photos-step`): the header, progress, title, photo button, then the
/// private name and the protection line (private) or the one short line (public), and the actions.
struct SignupProfileStepView<PickerContent: View>: View {
    @Environment(\.theme) private var theme
    let kind: ProfileImageKind
    let state: ProfileImagePickerState
    /// Your public username (without "@").
    let username: String
    /// The private step's name; nil only for the public step.
    var name: SignupNameInput?
    var background: ProfileBackground? = nil
    var lockdown = false
    let onChoose: (@escaping @Sendable () async throws -> Data) -> Void
    let onSkip: () -> Void
    let onContinue: () -> Void
    var onRatherNot: () -> Void = {}
    /// Lockdown is on: choose or change the drawing that stands in for the face photo.
    var onDraw: (() -> Void)?
    @ViewBuilder var picker: () -> PickerContent
    @State private var choosing = false
    @State private var item: PhotosPickerItem?
    @State private var protectOpen = false

    private var busy: Bool { state.busy }
    private var draws: Bool { kind == .private && lockdown && onDraw != nil }
    private var drawing: DrawnPicture? { draws ? DrawnPictures.shared.own : nil }
    /// The crop editor and the check results need the full picker; otherwise the header is the picker.
    private var pickerOpen: Bool { state.cropping || state.step == "rejected" }
    private var phone: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            Text(kind == .private && lockdown ? PrivateName.stepProgress(photoRequired: false) : ProfileImageCopy.stepProgress(kind))
                .font(.lexend(12.5, .medium, relativeTo: .caption))
                .kerning(0.25)
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("profile-photos-progress")
            Text(draws ? L10n.Drawings.stepTitle : ProfileImageCopy.stepTitle(kind))
                .font(.lexend(21.6, .semibold, relativeTo: .title2))
                .foregroundStyle(theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("profile-photos-title")
            if pickerOpen { picker() } else { photoButton }
            if kind == .private, let name {
                PrivateNameField(text: name.name, error: name.error, disabled: name.saving,
                                 identifier: "signup-private-name", onSubmit: onContinue)
                if !draws { protect }
                if lockdown {
                    Text(ProfileImageCopy.lockdownNote)
                        .font(.lexend(13.6))
                        .foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("face-lockdown-note")
                }
            } else {
                Text(ProfileImageCopy.shortLine(.public))
                    .font(.lexend(14.7))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("profile-photos-line")
            }
            actions.padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-photos-step")
        .photosPicker(isPresented: $choosing, selection: $item, matching: .images)
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            onChoose {
                guard let data = try await picked.loadTransferable(type: Data.self) else { throw ProfilePhotoError.unreadable }
                return data
            }
        }
    }

    private func choose() {
        guard !busy else { return }
        if draws, let onDraw { onDraw(); return }
        #if DEBUG
        if SignupTestCore.active {
            onChoose { try SignupTestCore.picture() }
            return
        }
        #endif
        choosing = true
    }

    // MARK: Header

    /// The real profile header as it will look: the private step shows the typed name with
    /// @username under it; the public one the username alone.
    private var header: some View {
        let typed = name?.name.wrappedValue.trimmingCharacters(in: .whitespaces) ?? ""
        let shownName = kind == .private && !typed.isEmpty ? typed : username
        return ProfileHeaderView(name: shownName,
                                 handle: kind == .private ? DisplayName.ownHandleLine(name: shownName, handle: username) : nil,
                                 photo: drawing == nil ? state.preview ?? "" : "", personId: "me", background: background,
                                 onEditPicture: { _ in choose() }, badges: true) { EmptyView() }
            .opacity(state.step == "checking" ? 0.6 : 1)
            .padding(.horizontal, -16)
            .padding(.top, -16)
            .padding(.bottom, -8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-photos-header")
    }

    // MARK: Pieces

    @ViewBuilder private var photoButton: some View {
        if draws ? drawing != nil : state.isDone {
            // `.pps-photo-link`: a quiet accent link once a picture is saved.
            Button(action: choose) {
                Text(draws ? L10n.Drawings.changeDrawing : ProfileImageCopy.photoButton(state))
                    .font(.lexend(14.7))
                    .foregroundStyle(theme.accent)
                    .padding(.vertical, 6).padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.pressableFlat)
            .disabled(busy)
            .accessibilityIdentifier("pps-choose")
        } else {
            ProfileButton(title: draws ? L10n.Drawings.chooseDrawing : ProfileImageCopy.photoButton(state), kind: .primary, identifier: "pps-choose", action: choose)
                .disabled(busy)
                .opacity(busy ? 0.55 : 1)
                .accessibilityHint(draws ? "" : ProfileImageCopy.chooseShort(kind))
        }
    }

    /// One short line with "How we protect it"; the details open on tap (web `<details>`).
    private var protect: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(Motion.fade) { protectOpen.toggle() } } label: {
                Text(protectLine)
                    .font(.lexend(14.7))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("face-protect-link")
            if protectOpen {
                Text(ProfileImageCopy.protectBody(phone: phone))
                    .font(.lexend(14.7))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("face-protect-body")
            }
        }
    }

    /// The short line in muted ink, then the link in the accent colour (one tap target).
    private var protectLine: AttributedString {
        var line = AttributedString(ProfileImageCopy.shortLine(.private) + " ")
        line.foregroundColor = theme.muted
        var link = AttributedString(ProfileImageCopy.protectLink)
        link.foregroundColor = theme.accent
        return line + link
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 10) {
            if kind == .private {
                let saving = name?.saving ?? false
                let ready = SignupSteps.canLeaveFaceStep(photoSaved: state.isDone, lockdown: lockdown) && !busy && !saving
                ProfileButton(title: saving ? PrivateName.saving : ProfileImageCopy.next(kind), kind: .primary,
                              identifier: "profile-photos-continue", fillsRow: true, action: onContinue)
                    .disabled(!ready)
                    .opacity(ready ? 1 : 0.45)
                if !lockdown {
                    // `.pps-rather-not`: quiet, muted, no fill.
                    Button(action: onRatherNot) {
                        Text(ProfileImageCopy.ratherNot)
                            .font(.lexend(14.1))
                            .foregroundStyle(theme.muted)
                            .padding(.vertical, 8).padding(.horizontal, 16)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.pressableFlat)
                    .disabled(saving)
                    .accessibilityIdentifier("face-rather-not")
                }
            } else if state.isDone {
                ProfileButton(title: ProfileImageCopy.next(kind), kind: .primary, identifier: "profile-photos-continue",
                              fillsRow: true, action: onContinue)
            } else {
                ProfileButton(title: ProfileImageCopy.skip, kind: .outline, identifier: "profile-photos-skip",
                              fillsRow: true, action: onSkip)
                    .disabled(busy)
                    .opacity(busy ? 0.45 : 1)
            }
        }
    }
}

// MARK: Live

/// After a NEW signup (not a login): the public, then the private step, in the bottom sheet
/// (web AccountGate `SignupPhotos`). The private step can't be closed.
struct SignupPhotosSheet: View {
    @Environment(\.theme) private var theme
    let live: LiveSession
    let step: ProfileImageKind
    @State private var contentHeight: CGFloat?

    var body: some View {
        BottomSheet(maxWidth: 480, closeDisabled: step == .private, close: close) {
            ScrollView {
                LiveSignupProfileStep(kind: step, live: live, onNext: {
                    withAnimation(Motion.fade) { live.nextSignupPhotoStep() }
                })
                .id(step)
                .padding(16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(maxHeight: contentHeight)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .topTrailing) {
                if step != .private {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .medium)).foregroundStyle(theme.ink)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(theme.surface))
                    }
                    .buttonStyle(.pressable)
                    .padding(12)
                    .accessibilityLabel(L10n.Common.close)
                    .accessibilityIdentifier("profile-photos-close")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ProfileImageCopy.stepTitle(step))
        }
        .accessibilityIdentifier("profile-photos-sheet")
    }

    private func close() {
        if step != .private { live.signupPhotoStep = nil }
    }
}

/// The live step: its own picker model per kind (`.id(kind)` starts each step fresh). The private
/// step saves the name through the core before moving on (web AccountGate `SignupPhotoStep`).
private struct LiveSignupProfileStep: View {
    @Environment(AppModel.self) private var model
    @State private var picker: ProfileImagePickerModel
    @State private var name = ""
    @State private var nameError = ""
    @State private var saving = false
    @State private var choosingDrawing = false
    let live: LiveSession
    let onNext: () -> Void

    init(kind: ProfileImageKind, live: LiveSession, onNext: @escaping () -> Void) {
        _picker = State(initialValue: ProfileImagePickerModel(kind: kind, backend: live, validate: { try ProfileImageProcessing.validate($0) },
                                                              initialCrop: ProfileImageProcessing.suggestFaceCrop,
                                                              prepare: { try await ProfileImageProcessing.preparePicture($0, crop: $1) },
            prepareAnnotated: { try await ProfileImageProcessing.preparePicture($0, crop: $1, strokes: $2) }))
        self.live = live
        self.onNext = onNext
        // The private name entered as a guest is kept (already in the private profile), editable.
        _name = State(initialValue: live.name)
    }

    var body: some View {
        let kind = picker.kind
        SignupProfileStepView(kind: kind, state: picker.state, username: live.username,
                              name: kind == .private
                                ? SignupNameInput(name: Binding(get: { name }, set: { name = $0; nameError = "" }),
                                                  error: nameError, saving: saving)
                                : nil,
                              background: ProfileBackgrounds.shown(for: model.state.me), lockdown: model.lockdownOn,
                              onChoose: { load in Task { await picker.choose(load) } },
                              onSkip: onNext, onContinue: kind == .private ? saveName : onNext,
                              onRatherNot: { choosingDrawing = true }, onDraw: { choosingDrawing = true }) {
            ProfileImagePickerView(kind: kind, state: picker.state,
                                   onChoose: { load in Task { await picker.choose(load) } },
                                   onSave: { point, strokes in Task { await picker.save(point, strokes: strokes) } },
                                   onRemove: { Task { await picker.remove() } },
                                   onReposition: { Task { await picker.reposition() } },
                                   onCancel: { picker.reset() })
        }
        .onDisappear { picker.discardPreviews() }
        // A drawing instead, with Lockdown mode; closing it leads back to the photo.
        .coverPresentation(isPresented: $choosingDrawing) { DrawnPictureSheet { choosingDrawing = false } }
    }

    private func saveName() {
        let lockdown = model.lockdownOn
        // Lockdown waives the private name and face photo (docs/specs/lockdown.md LD-2).
        guard !saving, SignupSteps.canLeaveFaceStep(photoSaved: picker.state.isDone, lockdown: lockdown) else { return }
        let problem = PrivateName.problem(name, required: !lockdown)
        guard problem.isEmpty else { nameError = problem; return }
        if lockdown, name.trimmingCharacters(in: .whitespaces).isEmpty { onNext(); return }
        saving = true
        Task {
            do {
                try await live.setPrivateName(name)
                saving = false
                onNext()
            } catch {
                saving = false
                nameError = CoreErrors.message(error)
            }
        }
    }
}
