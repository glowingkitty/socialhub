-- Voice and video calls (docs/specs/calls.md). The server relays opaque, end-to-end encrypted
-- signals and keeps who called whom when, as opaque ids, for 30 days (like delivered messages).
-- It never sees SDP, ICE candidates or keys.

CREATE TABLE IF NOT EXISTS calls (
	id VARCHAR(36) PRIMARY KEY,                -- random, chosen by the caller's device
	conversation_id VARCHAR(36) NOT NULL REFERENCES conversations (id) ON DELETE CASCADE,
	caller_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	media VARCHAR(8) NOT NULL,                 -- audio | video
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	answered_at TIMESTAMPTZ,
	answered_by VARCHAR(36),
	ended_at TIMESTAMPTZ,
	end_reason VARCHAR(16)                     -- completed | declined | missed | cancelled | busy | failed
);
CREATE INDEX IF NOT EXISTS ix_calls_conversation ON calls (conversation_id, created_at);
CREATE INDEX IF NOT EXISTS ix_calls_caller ON calls (caller_id, created_at);

-- Sealed signals (offer, answer, candidates, ringing, accept, decline, hang up), kept for at
-- most two minutes. One row per recipient account; each device reads with its own cursor.
CREATE TABLE IF NOT EXISTS call_signals (
	seq BIGSERIAL PRIMARY KEY,
	call_id VARCHAR(36) NOT NULL REFERENCES calls (id) ON DELETE CASCADE,
	recipient_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	sender_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	envelope TEXT NOT NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_call_signals_recipient ON call_signals (recipient_id, seq);
CREATE INDEX IF NOT EXISTS ix_call_signals_created ON call_signals (created_at);

-- Apple PushKit VoIP tokens (incoming calls while the app is closed). The push carries only
-- the call and chat ids.
CREATE TABLE IF NOT EXISTS voip_tokens (
	token VARCHAR(200) PRIMARY KEY,            -- hex, from PushKit
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	platform VARCHAR(8) NOT NULL,              -- ios | macos
	environment VARCHAR(12) NOT NULL,          -- sandbox | production
	created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_voip_tokens_account ON voip_tokens (account_id);
