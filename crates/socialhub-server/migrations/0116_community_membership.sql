-- Community admission, privacy, history handover and removal (docs/specs/community-spaces-and-membership.md).
-- A community is a group of people (communities, 0112); its channels are ordinary MLS group chats.

-- Channels belong to the community, not to a catalog place. Every existing channel's community
-- already has a communities row with the same ID (0112 created one per chat-backed place).
ALTER TABLE conversations DROP CONSTRAINT IF EXISTS conversations_community_id_fkey;
ALTER TABLE conversations ADD CONSTRAINT conversations_community_id_fkey
    FOREIGN KEY (community_id) REFERENCES communities(id) ON DELETE CASCADE;
-- A policy was only writable through one of the community's channels, so each one has a community.
DELETE FROM community_moderation_policies p WHERE NOT EXISTS (SELECT 1 FROM communities c WHERE c.id=p.community_id);
ALTER TABLE community_moderation_policies DROP CONSTRAINT IF EXISTS community_moderation_policies_community_id_fkey;
ALTER TABLE community_moderation_policies ADD CONSTRAINT community_moderation_policies_community_id_fkey
    FOREIGN KEY (community_id) REFERENCES communities(id) ON DELETE CASCADE;

ALTER TABLE communities
    -- open: joining admits at once; approval: an admin approves each request.
    ADD COLUMN join_mode TEXT NOT NULL DEFAULT 'open' CHECK (join_mode IN ('open','approval')),
    -- Up to five plain questions shown with a request (admin-written, public with the community).
    ADD COLUMN questions JSONB NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(questions)='array'),
    -- full (default): all retained history; from_join: only the member's admission interval;
    -- none: no join backfill.
    ADD COLUMN history_policy TEXT NOT NULL DEFAULT 'full' CHECK (history_policy IN ('full','from_join','none')),
    -- Bumped with every history policy change; history grants carry the version they were made for.
    ADD COLUMN policy_version INTEGER NOT NULL DEFAULT 1,
    ADD COLUMN created_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- One row per account and community. Several devices and channels count as one member.
CREATE TABLE community_members (
    community_id TEXT NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    -- active: counts against the cap; left; removed (an admin removed them; rejoining needs approval);
    -- banned (no rejoin until an admin unbans).
    state TEXT NOT NULL CHECK (state IN ('active','left','removed','banned')),
    role TEXT NOT NULL DEFAULT 'member' CHECK (role IN ('owner','admin','member')),
    -- Hidden from the public listing and the person's profile (privacy setting). Admins and
    -- channel members still see the membership they need for participation and moderation.
    hidden BOOLEAN NOT NULL DEFAULT false,
    -- The current (or last) admission interval; history from_join backfill stays inside it.
    admitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    ended_at TIMESTAMPTZ,
    ended_by TEXT REFERENCES accounts(id) ON DELETE SET NULL,
    -- false for a re-admission after an unban: no backfill, so nothing from the ban interval.
    backfill BOOLEAN NOT NULL DEFAULT true,
    -- Banned while a member: an unban admits them again. Banned as a stranger: it only lifts the ban.
    restore_on_unban BOOLEAN NOT NULL DEFAULT false,
    PRIMARY KEY (community_id, account_id)
);
CREATE INDEX community_members_active ON community_members (community_id) WHERE state='active';
CREATE INDEX community_members_by_account ON community_members (account_id, community_id);

-- Owners of existing communities are their first members; so is everyone in one of their channels.
INSERT INTO community_members (community_id, account_id, state, role)
SELECT id, owner_id, 'active', 'owner' FROM communities ON CONFLICT DO NOTHING;
INSERT INTO community_members (community_id, account_id, state, role, admitted_at)
SELECT c.community_id, m.account_id, 'active', 'member', min(m.joined_at)
FROM conversations c JOIN conversation_members m ON m.conversation_id=c.id AND m.active
WHERE c.community_id IS NOT NULL GROUP BY c.community_id, m.account_id
ON CONFLICT DO NOTHING;

-- Requests to an approval community. A request reserves no place and grants no channel.
-- Answers are visible to the community's admins only and go with the request.
CREATE TABLE community_join_requests (
    id TEXT PRIMARY KEY,
    community_id TEXT NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    answers JSONB NOT NULL DEFAULT '[]'::jsonb,
    state TEXT NOT NULL DEFAULT 'pending' CHECK (state IN ('pending','approved','declined','withdrawn')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    decided_at TIMESTAMPTZ,
    decided_by TEXT REFERENCES accounts(id) ON DELETE SET NULL
);
CREATE UNIQUE INDEX community_join_requests_open ON community_join_requests (community_id, account_id) WHERE state='pending';

-- A member admitted to the community but not yet in a channel's MLS group: any current member's
-- device may commit the add (the server admitted them; it cannot add anyone to the MLS group).
CREATE TABLE community_channel_adds (
    conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    admitted_at TIMESTAMPTZ NOT NULL,
    -- History from join date: a fresh epoch must start after the admission before anything else
    -- is sent, so no archive key handed to the member also opens earlier messages.
    cutover_done BOOLEAN NOT NULL DEFAULT false,
    lease_device TEXT,
    lease_until TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (conversation_id, account_id)
);

-- When each archive epoch started (NULL: before this migration, i.e. before any admission).
ALTER TABLE chat_epochs ADD COLUMN created_at TIMESTAMPTZ;
ALTER TABLE chat_epochs ALTER COLUMN created_at SET DEFAULT now();

-- Device-to-device history handover for one channel, one admitted member and one destination
-- device, under one policy version. The holder's device seals the permitted records to the
-- destination device; the server sees only ids, sequences and sizes.
CREATE TABLE community_history_grants (
    id TEXT PRIMARY KEY,
    community_id TEXT NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    destination_device_id TEXT NOT NULL,
    policy TEXT NOT NULL CHECK (policy IN ('full','from_join')),
    policy_version INTEGER NOT NULL,
    -- Records allowed: sequence < before_sequence (the MLS add), and for from_join created at
    -- or after admitted_at. Retained records only (chat_send_log.expires_at in the future).
    admitted_at TIMESTAMPTZ NOT NULL,
    before_sequence INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'queued' CHECK (state IN ('queued','leased','sealed','delivered','cancelled','expired')),
    holder_account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
    holder_device_id TEXT,
    lease_until TIMESTAMPTZ,
    attempts INTEGER NOT NULL DEFAULT 0,
    -- The destination device's signed one-time public key (X-Wing) the holder seals to.
    destination_key JSONB,
    record_ids TEXT[] NOT NULL DEFAULT '{}',
    epoch_ids TEXT[] NOT NULL DEFAULT '{}',
    -- The sealed transfer (envelope JSON), until the destination confirms it stored it.
    sealed JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL,
    UNIQUE (conversation_id, account_id, destination_device_id, policy_version, admitted_at)
);
CREATE INDEX community_history_grants_open ON community_history_grants (conversation_id, state)
    WHERE state IN ('queued','leased');
CREATE INDEX community_history_grants_by_device ON community_history_grants (destination_device_id)
    WHERE state='sealed';
