CREATE TABLE tutor_legitimacy_proofs (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  profile_id BIGINT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  image_key VARCHAR(80) NOT NULL UNIQUE,
  content_type TEXT NOT NULL
    CHECK (content_type IN ('image/jpeg', 'image/png', 'image/webp')),
  file_size_bytes INTEGER NOT NULL CHECK (file_size_bytes BETWEEN 1 AND 5242880),
  caption VARCHAR(160),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_tutor_legitimacy_proofs_profile
  ON tutor_legitimacy_proofs (profile_id, id);

GRANT SELECT, INSERT, UPDATE, DELETE ON tutor_legitimacy_proofs TO tutormatch_app;
GRANT USAGE, SELECT ON SEQUENCE tutor_legitimacy_proofs_id_seq TO tutormatch_app;
