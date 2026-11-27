-- End-to-end encrypted peer cards: a person's chosen name, sealed to one peer's receiving key.
-- The server stores the signed packet only; it never sees the name. Connection requests may
-- now also be 'declined' by their recipient (the state column has no CHECK constraint).
CREATE TABLE peer_cards (
    owner_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    peer_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    version BIGINT NOT NULL,
    packet JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (owner_id, peer_id)
);
CREATE INDEX peer_cards_peer ON peer_cards (peer_id);
