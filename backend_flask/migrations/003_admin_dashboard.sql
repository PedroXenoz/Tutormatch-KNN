CREATE TABLE verification_requests (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tutor_id BIGINT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected')),
  evidence_note VARCHAR(1000) NOT NULL,
  evidence_key VARCHAR(80) NOT NULL UNIQUE,
  submitted_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  reviewed_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
  reviewed_at TIMESTAMPTZ,
  decision_reason VARCHAR(1000)
);
CREATE UNIQUE INDEX uq_verification_pending_tutor
  ON verification_requests (tutor_id)
  WHERE status = 'pending';
CREATE INDEX idx_verification_status_submitted
  ON verification_requests (status, submitted_at);

CREATE TABLE admin_audit_log (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  admin_id BIGINT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  action VARCHAR(80) NOT NULL,
  target_type VARCHAR(40) NOT NULL,
  target_id VARCHAR(80) NOT NULL,
  reason VARCHAR(1000) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX idx_admin_audit_created
  ON admin_audit_log (created_at DESC, id DESC);
CREATE INDEX idx_admin_audit_target
  ON admin_audit_log (target_type, target_id, created_at DESC);

GRANT SELECT, INSERT, UPDATE ON verification_requests TO tutormatch_app;
GRANT SELECT, INSERT ON admin_audit_log TO tutormatch_app;
GRANT USAGE, SELECT ON SEQUENCE verification_requests_id_seq TO tutormatch_app;
GRANT USAGE, SELECT ON SEQUENCE admin_audit_log_id_seq TO tutormatch_app;

ALTER TABLE reports
  ADD COLUMN resolved_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
  ADD COLUMN resolved_at TIMESTAMPTZ,
  ADD COLUMN resolution_note VARCHAR(1000);
