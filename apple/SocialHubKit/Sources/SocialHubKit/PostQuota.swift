// Posting quotas of the account's plan (`post_quota`, `GET /me/quota`; docs/specs/subscriptions.md):
// the composer's quota line, the cost of a draft and the friendly limit-reached sentences. The
// server counts and enforces; this only words what it reports. Demo mode derives the same shape
// from the posts made on this device (`PostQuota.fixture`). Exact web strings.
//
// Web counterparts: frontend/src/lib/post-quota.ts (draftCost, exceeded, tightest, quotaLine,
// limitMessage, promoNote, quotaError, fixtureQuota), frontend/src/lib/components/PostComposer.tsx
import Foundation

public enum QuotaName: String, CaseIterable, Sendable {
    case publicPosts = "public_posts"
    case publicMedia = "public_media"
    case privatePosts = "private_posts"
    case privateMedia = "private_media"
    /// Videos, public and private: their own allowance (owner decision, 29 Nov 2026); they no
    /// longer take public photo units.
    case videos = "videos"
    case videoMinutes = "video_minutes"
    case uploadBytes = "upload_bytes"
}

public struct QuotaPeriod: Equatable, Sendable {
    public enum Kind: String, Sendable { case month, day }
    public var kind: Kind
    public var limit: Int
    public var used: Int
    public var left: Int
    public var resetsAt: Date

    public init(kind: Kind, limit: Int, used: Int, resetsAt: Date) {
        self.kind = kind; self.limit = limit; self.used = used; self.left = max(0, limit - used); self.resetsAt = resetsAt
    }

    init?(_ json: JSONValue, kind: Kind) {
        guard json.object != nil, let limit = json["limit"].int else { return nil }
        self.kind = kind
        self.limit = limit
        used = json["used"].int ?? 0
        left = json["left"].int ?? max(0, limit - used)
        resetsAt = json["resets_at"].string.flatMap(LivePosts.date) ?? .distantFuture
    }
}

public struct QuotaMetric: Equatable, Sendable {
    public var month: QuotaPeriod?
    public var day: QuotaPeriod?
    public init(month: QuotaPeriod?, day: QuotaPeriod? = nil) { self.month = month; self.day = day }

    /// The period with less left (ties: the day, which resets sooner).
    public var tightest: QuotaPeriod? {
        guard let day, let month else { return day ?? month }
        return day.left <= month.left ? day : month
    }
}

/// What is left of the plan's posting quotas.
public struct PostQuota: Equatable, Sendable {
    /// "free" | "plus" | "pro" | "max": the plan in force (the launch promo's while it lasts).
    public var plan: String
    public var ownPlan: String
    public var promoUntil: Date?
    public var enforced: Bool
    public var photoUnits: Int
    public var videoUnits: Int
    public var quotas: [QuotaName: QuotaMetric]

    public init(plan: String = "free", ownPlan: String = "free", promoUntil: Date? = nil, enforced: Bool = true,
                photoUnits: Int = 1, videoUnits: Int = 0, quotas: [QuotaName: QuotaMetric]) {
        self.plan = plan; self.ownPlan = ownPlan; self.promoUntil = promoUntil; self.enforced = enforced
        self.photoUnits = photoUnits; self.videoUnits = videoUnits; self.quotas = quotas
    }

    /// nil for anything that is not a quota object.
    public init?(_ json: JSONValue) {
        guard json.object != nil, json["quotas"].object != nil else { return nil }
        plan = json["plan"].string ?? "free"
        ownPlan = json["own_plan"].string ?? plan
        promoUntil = json["promo_until"].string.flatMap(LivePosts.date)
        enforced = json["enforced"].bool ?? true
        photoUnits = json["units"]["photo"].int ?? 1
        videoUnits = json["units"]["video"].int ?? 0
        var quotas: [QuotaName: QuotaMetric] = [:]
        for name in QuotaName.allCases {
            let metric = json["quotas"][name.rawValue]
            quotas[name] = QuotaMetric(month: QuotaPeriod(metric["month"], kind: .month), day: QuotaPeriod(metric["day"], kind: .day))
        }
        self.quotas = quotas
    }

    public func tightest(_ name: QuotaName) -> QuotaPeriod? { quotas[name]?.tightest }

    /// The Free plan's numbers (the server's defaults, `limits.rs`): (month, day).
    static let free: [QuotaName: (Int?, Int?)] = [
        .publicPosts: (100, 10), .publicMedia: (20, 5), .privatePosts: (300, nil),
        .privateMedia: (150, 30), .videos: (2, 1), .videoMinutes: (10, nil), .uploadBytes: (1_073_741_824, nil),
    ]

    /// The demo's quota: the Free plan, counting the posts made on this device (`isLocal`).
    public static func fixture(posts: [Post], meId: String, now: Date = Date(), isLocal: (Post) -> Bool) -> PostQuota {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let dayStart = utc.startOfDay(for: now)
        let monthStart = utc.date(from: utc.dateComponents([.year, .month], from: now)) ?? dayStart
        let monthEnd = utc.date(byAdding: .month, value: 1, to: monthStart) ?? now
        let dayEnd = utc.date(byAdding: .day, value: 1, to: dayStart) ?? now
        let mine = posts.filter { $0.authorId == meId && $0.createdAt != nil && isLocal($0) }
        func count(_ isPublic: Bool, since: Date) -> Int {
            mine.filter { ($0.audience == "public") == isPublic && $0.createdAt! >= since }.count
        }
        func videos(since: Date) -> Int {
            mine.filter { post in
                post.createdAt! >= since && (post.video != nil || (post.attachments?.contains { $0.duration != nil } ?? false))
            }.count
        }
        let used: [QuotaName: (Int, Int)] = [
            .publicPosts: (count(true, since: monthStart), count(true, since: dayStart)),
            .privatePosts: (count(false, since: monthStart), count(false, since: dayStart)),
            .videos: (videos(since: monthStart), videos(since: dayStart)),
        ]
        var quotas: [QuotaName: QuotaMetric] = [:]
        for name in QuotaName.allCases {
            let (month, day) = free[name] ?? (nil, nil)
            let (m, d) = used[name] ?? (0, 0)
            quotas[name] = QuotaMetric(month: month.map { QuotaPeriod(kind: .month, limit: $0, used: m, resetsAt: monthEnd) },
                                       day: day.map { QuotaPeriod(kind: .day, limit: $0, used: d, resetsAt: dayEnd) })
        }
        return PostQuota(quotas: quotas)
    }
}

/// What a draft would use.
public typealias QuotaCost = [QuotaName: Int]

public enum QuotaCopy {
    static let planNames = ["free": "Free", "plus": "Plus", "pro": "Pro", "max": "Max"]

    /// Minutes a post's videos count, rounded up per video (a video counts at least one).
    public static func videoMinutes(_ media: [PreparedPostMedia]) -> Int {
        media.filter(\.isVideo).reduce(0) { $0 + max(1, Int(((($1.duration ?? 0) / 60)).rounded(.up))) }
    }

    /// What posting this draft counts, by the server's rules (a public video is `videoUnits` units).
    public static func cost(audience: String, media: [PreparedPostMedia], quota: PostQuota) -> QuotaCost {
        let videos = media.filter(\.isVideo).count
        let minutes = videoMinutes(media)
        // Videos have their own allowance (`videos`); they no longer take photo units (units.video is 0).
        var cost: QuotaCost = audience == "public"
            ? [.publicPosts: 1, .publicMedia: (media.count - videos) * quota.photoUnits + videos * quota.videoUnits, .videoMinutes: minutes]
            : [.privatePosts: 1, .privateMedia: media.count, .videoMinutes: minutes]
        if videos > 0 { cost[.videos] = videos }
        return cost
    }

    /// The first quota this draft would go over, if the server enforces them. A period that has
    /// ended meanwhile is no reason to stop (the server has the fresh count).
    public static func exceeded(_ quota: PostQuota?, cost: QuotaCost, now: Date = Date()) -> QuotaName? {
        guard let quota, quota.enforced else { return nil }
        for name in QuotaName.allCases {
            let amount = cost[name] ?? 0
            guard amount > 0, let metric = quota.quotas[name] else { continue }
            if [metric.month, metric.day].contains(where: { period in
                guard let period else { return false }
                return amount > period.left && period.resetsAt > now
            }) { return name }
        }
        return nil
    }

    static func span(_ kind: QuotaPeriod.Kind) -> String { kind == .day ? "today" : "this month" }

    /// "1 December" in UTC (the server's periods are UTC).
    static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: date)
    }

    /// When a period starts again, in words: "tomorrow" or "on 1 December".
    public static func resetWords(_ period: QuotaPeriod) -> String {
        period.kind == .day ? "tomorrow" : "on \(dayMonth(period.resetsAt))"
    }

    public static func bytes(_ value: Int) -> String {
        let gib = Double(value) / 1_073_741_824
        if gib >= 1 {
            return gib == gib.rounded() ? "\(Int(gib)) GB" : String(format: "%.1f GB", gib)
        }
        return "\(max(1, Int((Double(value) / 1_048_576).rounded()))) MB"
    }

    /// "Plus until 28 December 2026, a launch gift." while the launch promo lasts.
    public static func promoNote(_ quota: PostQuota?, timeZone: TimeZone = .current) -> String {
        guard let quota, let until = quota.promoUntil else { return "" }
        return "\(planNames[quota.plan] ?? quota.plan.capitalized) until \(ComposerCopy.date(until, timeZone: timeZone)), a launch gift."
    }

    /// The composer's quota line for this audience and draft, e.g. "9 of 10 public posts left today ·
    /// 3 of 5 public photos left today". Empty without a quota.
    /// Posts left for this audience at which the composer starts to say so (owner request,
    /// 29 Nov 2026; web `QUOTA_NOTE_AT`).
    public static let noteAt = 2

    /// The composer's quota note (web `quotaNote`): nothing while there is room (the server
    /// enforces the limits in the background); a gentle note when `noteAt` or fewer posts are left
    /// for this audience, e.g. "2 public posts left today. More tomorrow." Used up is `limitMessage`.
    public static func note(_ quota: PostQuota?, audience: String, now: Date = Date()) -> String {
        guard let quota, quota.enforced,
              let t = quota.tightest(audience == "public" ? .publicPosts : .privatePosts),
              t.left > 0, t.left <= noteAt, t.resetsAt > now else { return "" }
        let noun = audience == "public" ? "public post" : "post to Met and Close friends"
        let plural = audience == "public" ? "public posts" : "posts to Met and Close friends"
        return "\(t.left) \(t.left == 1 ? noun : plural) left \(span(t.kind)). More \(resetWords(t))."
    }

    public static func limitMessage(_ name: QuotaName, quota: PostQuota?, hasVideo: Bool = false) -> String {
        let draft = "Your draft is still here."
        guard let quota, let t = quota.tightest(name) else { return "You’ve reached a limit of your plan for now. \(draft)" }
        let when = resetWords(t)
        let span = span(t.kind)
        switch name {
        case .publicPosts:
            return "You’ve shared all \(t.limit) public posts for \(span). You can post publicly again \(when), or share this with Met or Close friends now. \(draft)"
        case .publicMedia:
            let video = hasVideo ? " (a video counts as \(quota.videoUnits))" : ""
            return "This post has more public photos than you have left \(span): \(t.left) of \(t.limit)\(video). Remove some, share it with Met or Close friends, or post it publicly \(when). \(draft)"
        case .privatePosts:
            return "You’ve shared all \(t.limit) posts to Met and Close friends for \(span). You can post again \(when). \(draft)"
        case .privateMedia:
            return "This post has more photos and videos than you have left \(span): \(t.left) of \(t.limit). Remove some, or post them \(when). \(draft)"
        case .videos:
            return "You’ve shared all \(t.limit) videos for \(span). You can add a video again \(when), or post photos now. \(draft)"
        case .videoMinutes:
            return "This video is longer than the \(t.left) of \(t.limit) video minutes you have left \(span). Choose a shorter video, or post it \(when). \(draft)"
        case .uploadBytes:
            return "You’ve uploaded \(bytes(t.limit)) \(span), the limit of your plan. Uploads open again \(when). \(draft)"
        }
    }

    /// The quota a server `quota_*` error names, if any.
    public static func quotaError(_ error: Error) -> QuotaName? {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return QuotaName.allCases.first { raw.contains("quota_\($0.rawValue)") }
    }
}
