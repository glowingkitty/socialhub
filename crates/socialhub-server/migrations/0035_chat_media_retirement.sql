-- An opaque handle for a set of encrypted objects with a per-recipient delivery lifetime.
CREATE TABLE chat_media_retirements (
    id text PRIMARY KEY,
    conversation_id text NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    owner_id text NOT NULL REFERENCES accounts(id) ON DELETE CASCADE
);

CREATE TABLE chat_media_retirement_objects (
    retirement_id text NOT NULL REFERENCES chat_media_retirements(id) ON DELETE CASCADE,
    object_id text PRIMARY KEY REFERENCES media_objects(id) ON DELETE CASCADE
);

CREATE INDEX chat_media_retirement_objects_set ON chat_media_retirement_objects(retirement_id);

CREATE TABLE chat_media_retirement_recipients (
    retirement_id text NOT NULL REFERENCES chat_media_retirements(id) ON DELETE CASCADE,
    account_id text NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    deadline timestamptz,
    PRIMARY KEY (retirement_id, account_id)
);
