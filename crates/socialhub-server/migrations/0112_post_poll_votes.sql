CREATE TABLE post_poll_votes (
    post_id VARCHAR(36) NOT NULL REFERENCES posts (id) ON DELETE CASCADE,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    answers INT[] NOT NULL,
    PRIMARY KEY (post_id, account_id)
);
CREATE INDEX post_poll_votes_account ON post_poll_votes (account_id);
