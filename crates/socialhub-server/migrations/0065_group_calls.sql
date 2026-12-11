-- Group calls (docs/specs/calls.md "Group calls"): a call in a group chat is a mesh of the
-- members' devices. The server keeps who is in the call (opaque account ids and participant ids,
-- whether they send video) only while the call runs, to enforce the caps and end the call when
-- the last person leaves. Content, SDP and candidates stay in the sealed signals.
ALTER TABLE calls ADD COLUMN kind text NOT NULL DEFAULT 'direct';
-- The chat epoch the call's keys come from (an opaque id the server already knows from the chat);
-- members who join later need it to derive the call keys.
ALTER TABLE calls ADD COLUMN epoch_id text;

CREATE TABLE call_participants (
    call_id text NOT NULL REFERENCES calls(id) ON DELETE CASCADE,
    account_id text NOT NULL,
    -- `account id:join id` of the device in the call (one device per account and call).
    participant text NOT NULL,
    video boolean NOT NULL DEFAULT false,
    joined_at timestamptz NOT NULL,
    -- Refreshed by the device every few seconds; a device that stops is out of the call.
    seen_at timestamptz NOT NULL,
    left_at timestamptz,
    PRIMARY KEY (call_id, account_id)
);
CREATE INDEX call_participants_live ON call_participants (call_id) WHERE left_at IS NULL;
-- At most one running group call per chat.
CREATE INDEX calls_running_group ON calls (conversation_id) WHERE kind = 'group' AND ended_at IS NULL;
