// A guest reached a real limit: the free way first, then Plus (Guest and Plus). One look for all of
// them; the words and numbers come from where the limit is. Behind `GuestPlus`.
//
// Web counterparts: frontend/src/lib/components/LimitSheet.tsx, GroupLimitSheet.tsx, FileLimitSheet.tsx
import SwiftUI
import SocialHubKit

struct LimitSheet: View {
    struct Way { let icon: LucideIcon; let title: String; let note: String }

    @Environment(\.theme) private var theme
    let title: String
    let note: String
    /// What works without paying; it really has to. Nil when nothing does.
    let free: Way?
    let plus: Way
    /// The App Store's; without one the line is missing.
    let price: String?
    var leave = L10n.Onboarding.notNow
    let goFree: () -> Void
    let signUp: () -> Void
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: title, note: note, tint: .hex(0x6b3a28), closeIdentifier: "limit-close", identifier: "limit", close: close) {
            VStack(spacing: 10) {
                if let free {
                    Button(action: goFree) { row(free, leads: true) }
                        .buttonStyle(PressableStyle())
                        .accessibilityIdentifier("limit-free")
                }
                row(plus, leads: false)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("limit-plus-way")
                RefinedMainButton(title: L10n.Billing.plusSignUp, icon: .sparkles, maxWidth: .infinity, height: 56,
                                  identifier: "limit-plus", action: signUp)
                if let price {
                    Text(price).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.82)).multilineTextAlignment(.center)
                        .padding(.bottom, 6)
                        .accessibilityIdentifier("limit-price")
                }
                Button(action: close) {
                    Text(leave).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("limit-later")
            }
        }
    }

    private func row(_ way: Way, leads: Bool) -> some View {
        HStack(spacing: 14) {
            RefinedIcon(way.icon, size: 22)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.ink.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(way.title).font(.lexend(16, .semibold))
                Text(way.note).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.82))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if leads { RefinedIcon(.chevronRight, size: 20) }
        }
        .foregroundStyle(theme.ink)
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 10)
        .frame(minHeight: 68)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(theme.isDark ? Color.hex(0x100e0e).opacity(0.45) : theme.surface.opacity(0.72)))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// "Six people is a big group": whoever has no Plus wants one more than their group may hold.
struct GroupLimit: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var shown: Bool

    func body(content: Content) -> some View {
        let limits = model.planLimits
        let size = limits.groupMembers ?? 5
        content.refinedSheet(isPresented: $shown) {
            LimitSheet(title: L10n.Groups.limitTitle, note: L10n.Groups.limitNote(count: L10nFormat.number(size)),
                       free: .init(icon: .usersRound, title: L10n.Groups.limitFree(count: L10nFormat.number(size)), note: L10n.Groups.limitFreeNote),
                       plus: .init(icon: .sparkles, title: L10n.Groups.limitPlus(count: L10nFormat.number(limits.plusGroupMembers ?? 50)), note: L10n.Groups.limitPlusNote),
                       price: PlanStore.shared.plusPrices.map { L10n.Billing.keepSafePrice(price: $0.month) },
                       goFree: { shown = false },
                       signUp: {
                           shown = false
                           model.signUpForPlus()
                       },
                       close: { shown = false })
        }
    }
}

/// Asks about a file over the plan's size before anything is sent (web `file-limit.ts`).
@MainActor
@Observable
final class FileLimitAsk {
    static let shared = FileLimitAsk()
    struct Question: Equatable {
        var video: Bool
        var size: Int
        /// About what the smaller version will have; nil: none that still looks good.
        var smaller: Int?
    }
    private(set) var question: Question?
    /// Stays while the sheet slides away.
    private(set) var last = Question(video: true, size: 0)
    @ObservationIgnored private var reply: CheckedContinuation<Bool, Never>?

    /// True: send the smaller version.
    func ask(_ next: Question) async -> Bool {
        answer(false)
        last = next
        question = next
        return await withCheckedContinuation { reply = $0 }
    }
    func answer(_ smaller: Bool) {
        question = nil
        reply?.resume(returning: smaller)
        reply = nil
    }
    /// `-SHFileLimit video|long|file` (UI tests and screenshots).
    func showForTests() {
        let arguments = ProcessInfo.processInfo.arguments
        guard GuestPlus.isOn(), arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHFileLimit"),
              arguments.indices.contains(index + 1) else { return }
        let mb = 1024 * 1024
        last = switch arguments[index + 1] {
        case "file": Question(video: false, size: 14 * mb)
        case "long": Question(video: true, size: 96 * mb)
        default: Question(video: true, size: 48 * mb, smaller: 9 * mb)
        }
        question = last
    }
}

/// "This video is too big", wherever a file is sent from.
struct FileLimitHost: ViewModifier {
    @Environment(AppModel.self) private var model
    private var ask: FileLimitAsk { .shared }

    func body(content: Content) -> some View {
        let limits = model.planLimits
        let shown = ask.question ?? ask.last
        content
            .onAppear { ask.showForTests() }
            .refinedSheet(isPresented: Binding(get: { ask.question != nil }, set: { if !$0 { ask.answer(false) } })) {
                LimitSheet(title: shown.video ? L10n.Chats.limitVideoTitle : L10n.Chats.limitFileTitle,
                           note: L10n.Chats.limitFileNote(size: FileLimit.size(shown.size), max: FileLimit.size(limits.fileBytes ?? 10 * 1024 * 1024)),
                           free: shown.smaller.map {
                               .init(icon: .video, title: L10n.Chats.limitSmaller, note: L10n.Chats.limitSmallerNote(size: FileLimit.size($0)))
                           },
                           plus: .init(icon: .sparkles, title: L10n.Chats.limitFilePlus(max: FileLimit.size(limits.plusFileBytes ?? 100 * 1024 * 1024)),
                                       note: L10n.Chats.limitFilePlusNote),
                           price: PlanStore.shared.plusPrices.map { L10n.Billing.keepSafePrice(price: $0.month) },
                           leave: L10n.Chats.limitFileLeave,
                           goFree: { ask.answer(true) },
                           signUp: { ask.answer(false); model.signUpForPlus() },
                           close: { ask.answer(false) })
            }
    }
}

extension AppModel {
    /// "Sign up for Plus" from a limit: guests sign up first, everybody else goes on to payment.
    func signUpForPlus() {
        if guest.active { guest.openPlusSignup() } else { PlanStore.shared.startSignup() }
    }

    /// The items as the plan lets them go; throws `FileNotSent` when somebody decides not to send.
    /// `agreed`: they already chose the smaller version for this share.
    func fitToPlan(_ items: [(PreparedPostMedia, blur: String?, filename: String?)], attachments: [ChatFileUpload],
                   files: PostDraftFiles, agreed: Bool = false) async throws -> [(PreparedPostMedia, blur: String?, filename: String?)] {
        if let live = guest.live, !live.planLimitsKnown { await live.refreshPlanLimits() }
        let limits = planLimits
        guard let limit = limits.fileBytes else { return items }
        func tooLarge(_ bytes: Int) -> FileOverLimit {
            FileOverLimit(text: L10n.Chats.fileOverLimit(size: FileLimit.size(bytes), max: FileLimit.size(limit)))
        }
        for file in attachments where file.data.count > limit {
            guard limits.free else { throw tooLarge(file.data.count) }
            _ = await FileLimitAsk.shared.ask(.init(video: false, size: file.data.count))
            throw FileNotSent()
        }
        var out: [(PreparedPostMedia, blur: String?, filename: String?)] = []
        var made: [String] = []
        do {
            for item in items {
                guard item.0.fileBytes > limit else { out.append(item); continue }
                guard limits.free else { throw tooLarge(item.0.fileBytes) }
                let target = FileLimit.target(limit)
                let can = item.0.kind == .video && PostVideoPolicy.smaller(target, seconds: item.0.duration) != nil
                var go = agreed && can
                if !go {
                    go = await FileLimitAsk.shared.ask(.init(video: item.0.kind == .video, size: item.0.fileBytes, smaller: can ? target : nil))
                }
                guard go, can else {
                    throw FileNotSent()
                }
                let source = files.url(item.0, .full)
                let small = try await Task.detached { try await PostMediaProcessing.video(source, files: files, maxBytes: target) }.value
                guard small.fileBytes <= limit else {
                    files.remove(small.id)
                    throw tooLarge(small.fileBytes)
                }
                files.remove(item.0.id)
                made.append(small.id)
                out.append((small, item.blur, item.filename))
            }
            return out
        } catch {
            made.forEach { files.remove($0) }
            throw error
        }
    }
}

/// Over the plan's size with nothing to offer.
struct FileOverLimit: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

/// They decided not to send it.
struct FileNotSent: Error {}
