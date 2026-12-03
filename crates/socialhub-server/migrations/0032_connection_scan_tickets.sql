CREATE TABLE connection_scan_tickets (
    digest TEXT PRIMARY KEY,
    issuer_id VARCHAR(36) NOT NULL,
    code_expires_at BIGINT NOT NULL,
    expires_at BIGINT NOT NULL,
    request_id VARCHAR(36) REFERENCES connection_requests(id) ON DELETE CASCADE,
    FOREIGN KEY (issuer_id, code_expires_at) REFERENCES connection_codes(issuer_id, expires_at) ON DELETE CASCADE
);
CREATE INDEX connection_scan_tickets_expiry ON connection_scan_tickets (expires_at);
