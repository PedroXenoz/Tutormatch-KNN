CREATE TABLE report_evidence (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  report_id BIGINT NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  evidence_key VARCHAR(40) NOT NULL UNIQUE,
  content_type TEXT NOT NULL
    CHECK (content_type IN ('image/jpeg', 'image/png', 'image/webp')),
  file_size_bytes INTEGER NOT NULL CHECK (file_size_bytes BETWEEN 1 AND 5242880),
  uploaded_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_report_evidence_report
  ON report_evidence (report_id, id);

GRANT SELECT, INSERT ON report_evidence TO tutormatch_app;
GRANT USAGE, SELECT ON SEQUENCE report_evidence_id_seq TO tutormatch_app;
