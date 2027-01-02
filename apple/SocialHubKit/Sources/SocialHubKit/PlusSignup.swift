// Signing up for Plus (Guest and Plus): account, payment in the App Store, "You have Plus". What each
// answer of the App Store and the server leads to. Nothing is kept: the payment never leaves the app.
//
// Web counterpart: frontend/src/lib/plus-signup.ts
import Foundation

/// What came of asking the App Store for a plan.
public enum PurchaseOutcome: Equatable, Sendable {
    case applied
    case cancelled
    /// Ask to Buy or a payment that needs action.
    case pending
    /// Paid, but the server doesn't have it yet; StoreKit brings the transaction back.
    case unsent(String?)
    /// Nothing was bought, or the server refused it for good.
    case failed(String)
}

public enum PlusSignup {
    public enum View: Equatable, Sendable { case opening, stopped, unconfirmed, error(String), done }

    /// What is still here, on "You have Plus".
    public struct Kept: Equatable, Sendable {
        public let people: Int, chats: Int, notes: Int
        public init(people: Int, chats: Int, notes: Int) { self.people = people; self.chats = chats; self.notes = notes }
        public init(_ state: DemoState, live: Bool) {
            people = KeepSafe.metPeople(state.people, live: live).count
            chats = state.conversations.count { $0.request == nil }
            notes = state.contacts.count { !$0.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    /// Nil: to payment. Whoever has Plus already (the free first month) never pays, and asking again
    /// after paying never pays twice.
    public static func view(plan: String, checking: Bool) -> View? {
        plan != "free" ? .done : checking ? .unconfirmed : nil
    }

    public static func view(after outcome: PurchaseOutcome) -> View {
        switch outcome {
        case .applied: .done
        case .cancelled: .stopped
        case .pending, .unsent: .unconfirmed
        case .failed(let message): .error(message)
        }
    }

    /// "€3 a month, stop any time", or until when Plus is free.
    public static func price(_ status: BillingStatus?, month: String?, date: (Date) -> String) -> String? {
        guard let status else { return nil }
        if let sub = status.subscription, sub.entitled, sub.plan == "plus", sub.interval == "month", !sub.cancelAtPeriodEnd, let month {
            return L10n.Billing.keepSafePrice(price: month)
        }
        return BillingCopy.statusLine(status, date: date)
    }
}
