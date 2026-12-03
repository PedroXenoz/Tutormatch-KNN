CREATE TABLE search_impressions (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  search_id UUID NOT NULL,
  viewer_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  candidate_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  viewer_role TEXT NOT NULL CHECK (viewer_role IN ('student', 'tutor')),
  candidate_role TEXT NOT NULL CHECK (candidate_role IN ('student', 'tutor')),
  rank_position INTEGER NOT NULL CHECK (rank_position > 0),
  match_score SMALLINT NOT NULL CHECK (match_score BETWEEN 0 AND 100),
  feature_values JSONB NOT NULL
    CHECK (jsonb_typeof(feature_values) = 'object'),
  ranker_version TEXT NOT NULL,
  is_good_match BOOLEAN,
  feedback_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK (viewer_id <> candidate_id),
  CHECK (is_good_match IS NULL OR feedback_at IS NOT NULL),
  UNIQUE (search_id, candidate_id)
);

CREATE INDEX idx_search_impressions_feedback
  ON search_impressions (created_at)
  WHERE is_good_match IS NOT NULL;
CREATE INDEX idx_search_impressions_viewer_created
  ON search_impressions (viewer_id, created_at DESC);

GRANT SELECT, INSERT, UPDATE ON search_impressions TO tutormatch_app;
GRANT USAGE, SELECT ON SEQUENCE search_impressions_id_seq TO tutormatch_app;
