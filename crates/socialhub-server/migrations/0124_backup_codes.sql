CREATE TABLE account_backup_codes (
    account_id varchar(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    id varchar(32) NOT NULL,
    verifier varchar(64) NOT NULL,
    wrapper jsonb NOT NULL,
    PRIMARY KEY (account_id, id)
);
