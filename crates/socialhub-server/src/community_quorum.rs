//! Quorum rules for one immutable community message revision.
//!
//! The delivery service supplies the set of online, verified native accounts and snapshots
//! moderator membership. Its authenticated vote handler must bind the verdict to the immutable
//! revision and persist the assignment. This module handles account selection and voting only.

use rand::{rngs::OsRng, seq::SliceRandom};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Verdict {
    Clean,
    Borderline,
    Flag,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Outcome {
    Held,
    Clean,
    AdminReview,
    Ban,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct ReviewRound {
    sender: String,
    moderators_only: bool,
    moderators: BTreeSet<String>,
    // The first two review release. A third reviewer confirms enforcement only after
    // the first two have both flagged the same message.
    members: Vec<String>,
    votes: BTreeMap<String, Verdict>,
}

impl ReviewRound {
    pub fn select(
        sender: &str,
        moderators_only: bool,
        online_native_accounts: impl IntoIterator<Item = String>,
        moderator_accounts: &BTreeSet<String>,
    ) -> Self {
        let mut round = Self {
            sender: sender.to_owned(),
            moderators_only,
            moderators: BTreeSet::new(),
            members: Vec::new(),
            votes: BTreeMap::new(),
        };
        round.add_online_reviewers(online_native_accounts, moderator_accounts);
        round
    }

    /// Fill vacant seats without replacing a selected account when it goes offline. The caller
    /// uses the case's snapshotted policy and rejects votes from revoked or departed accounts.
    pub fn add_online_reviewers(
        &mut self,
        online_native_accounts: impl IntoIterator<Item = String>,
        moderator_accounts: &BTreeSet<String>,
    ) {
        let online: BTreeSet<_> = online_native_accounts
            .into_iter()
            .filter(|id| id != &self.sender)
            .collect();
        self.moderators
            .extend(online.intersection(moderator_accounts).cloned());
        if !self.moderators_only && self.members.len() < 3 {
            let mut candidates: Vec<_> = online
                .into_iter()
                .filter(|id| !self.members.contains(id))
                .collect();
            candidates.shuffle(&mut OsRng);
            self.members
                .extend(candidates.into_iter().take(3 - self.members.len()));
        }
    }

    pub fn may_vote(&self, account: &str) -> bool {
        self.moderators.contains(account)
            || self.members.iter().take(2).any(|id| id == account)
            || (self.members.get(2).is_some_and(|id| id == account)
                && self
                    .selections()
                    .all(|verdict| verdict == Some(Verdict::Flag)))
    }

    /// One immutable verdict per account. A duplicate with the same verdict is idempotent.
    pub fn vote(&mut self, account: &str, verdict: Verdict) -> bool {
        if !self.may_vote(account) {
            return false;
        }
        if let Some(recorded) = self.votes.get(account) {
            return *recorded == verdict;
        }
        self.votes.insert(account.to_owned(), verdict);
        true
    }

    fn selections(&self) -> impl Iterator<Item = Option<Verdict>> + '_ {
        self.members
            .iter()
            .take(2)
            .map(|id| self.votes.get(id).copied())
    }

    pub fn outcome(&self, expired: bool) -> Outcome {
        let moderator_votes = || self.moderators.iter().filter_map(|id| self.votes.get(id));
        let member_flags = self
            .members
            .iter()
            .filter(|id| self.votes.get(*id) == Some(&Verdict::Flag))
            .count();
        if moderator_votes().any(|v| *v == Verdict::Flag) || member_flags == 3 {
            return Outcome::Ban;
        }
        if moderator_votes().any(|v| *v == Verdict::Borderline)
            || self.selections().any(|v| v == Some(Verdict::Borderline))
        {
            return Outcome::AdminReview;
        }
        if (self.moderators_only && moderator_votes().any(|v| *v == Verdict::Clean))
            || (self.members.len() >= 2 && self.selections().all(|v| v == Some(Verdict::Clean)))
        {
            return Outcome::Clean;
        }
        let disagreement = self.selections().any(|v| v == Some(Verdict::Clean)) && member_flags > 0;
        if expired || disagreement {
            return Outcome::AdminReview;
        }
        if member_flags == 2
            && self
                .members
                .get(2)
                .is_some_and(|id| self.votes.contains_key(id))
        {
            return Outcome::AdminReview;
        }
        Outcome::Held
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn default_round() -> ReviewRound {
        ReviewRound {
            sender: "sender".into(),
            moderators_only: false,
            moderators: BTreeSet::from(["mod".into()]),
            members: ["a", "b", "c"].map(str::to_owned).to_vec(),
            votes: BTreeMap::new(),
        }
    }

    #[test]
    fn sampled_accounts_are_unique_and_exclude_the_sender() {
        let round = ReviewRound::select(
            "sender",
            false,
            ["sender", "mod", "a", "a", "b", "c", "d"].map(str::to_owned),
            &BTreeSet::from(["sender".into(), "mod".into()]),
        );
        assert_eq!(round.members.len(), 3);
        assert_eq!(round.members.iter().collect::<BTreeSet<_>>().len(), 3);
        assert!(round
            .members
            .iter()
            .all(|id| ["a", "b", "c", "d", "mod"].contains(&id.as_str())));
        assert!(!round.may_vote("sender"));
        assert!(round.may_vote("mod"));
    }

    #[test]
    fn vacant_seats_fill_when_native_members_return_without_resampling_existing_accounts() {
        let moderators = BTreeSet::new();
        let mut round =
            ReviewRound::select("sender", false, ["a", "a"].map(str::to_owned), &moderators);
        assert!(round.vote("a", Verdict::Flag));
        round.add_online_reviewers(["b", "sender"].map(str::to_owned), &moderators);
        assert!(round.vote("b", Verdict::Flag));
        assert_eq!(round.outcome(false), Outcome::Held);
        round.add_online_reviewers(["c", "a"].map(str::to_owned), &moderators);
        assert_eq!(round.members, ["a", "b", "c"]);
        assert!(round.vote("c", Verdict::Flag));
        assert_eq!(round.outcome(false), Outcome::Ban);
    }

    #[test]
    fn moderators_can_be_sampled_as_members_in_default_mode() {
        let mut round = ReviewRound::select(
            "sender",
            false,
            ["mod", "member"].map(str::to_owned),
            &BTreeSet::from(["mod".into()]),
        );
        assert!(round.vote("mod", Verdict::Clean));
        assert_eq!(round.outcome(false), Outcome::Held);
        assert!(round.vote("member", Verdict::Clean));
        assert_eq!(round.outcome(false), Outcome::Clean);
    }

    #[test]
    fn two_clean_votes_are_required_and_a_duplicate_cannot_change_a_vote() {
        let mut round = default_round();
        assert!(round.vote("a", Verdict::Clean));
        assert!(round.vote("a", Verdict::Clean));
        assert!(!round.vote("a", Verdict::Flag));
        assert_eq!(round.outcome(false), Outcome::Held);
        assert_eq!(round.outcome(true), Outcome::AdminReview);
        assert!(round.vote("b", Verdict::Clean));
        assert_eq!(round.outcome(false), Outcome::Clean);
    }

    #[test]
    fn a_moderator_or_three_selected_members_can_trigger_a_ban() {
        let mut round = default_round();
        assert!(!round.vote("c", Verdict::Flag));
        assert!(round.vote("a", Verdict::Flag));
        assert_eq!(round.outcome(false), Outcome::Held);
        assert!(round.vote("b", Verdict::Flag));
        assert_eq!(round.outcome(false), Outcome::Held);
        assert!(round.vote("c", Verdict::Flag));
        assert_eq!(round.outcome(false), Outcome::Ban);
        let mut round = default_round();
        assert!(round.vote("mod", Verdict::Flag));
        assert_eq!(round.outcome(false), Outcome::Ban);
    }

    #[test]
    fn moderators_only_excludes_ordinary_accounts_and_allows_moderator_release() {
        let mut round = ReviewRound::select(
            "sender",
            true,
            ["a", "b", "c", "mod"].map(str::to_owned),
            &BTreeSet::from(["mod".into()]),
        );
        assert!(!round.vote("a", Verdict::Clean));
        assert!(round.vote("mod", Verdict::Clean));
        assert_eq!(round.outcome(false), Outcome::Clean);
    }

    #[test]
    fn disagreement_and_uncertain_verdicts_go_to_review() {
        let mut round = default_round();
        assert!(round.vote("a", Verdict::Flag));
        assert!(round.vote("b", Verdict::Clean));
        assert_eq!(round.outcome(false), Outcome::AdminReview);
        let mut round = default_round();
        assert!(round.vote("a", Verdict::Borderline));
        assert_eq!(round.outcome(false), Outcome::AdminReview);
    }
}
