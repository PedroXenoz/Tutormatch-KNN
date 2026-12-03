CREATE TABLE users (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  role TEXT NOT NULL DEFAULT 'student'
    CHECK (role IN ('student', 'tutor', 'admin')),
  name VARCHAR(80) NOT NULL,
  first_name VARCHAR(50),
  middle_name VARCHAR(50),
  last_name VARCHAR(50),
  email VARCHAR(254) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  email_verified_at TIMESTAMPTZ,
  failed_attempts INTEGER NOT NULL DEFAULT 0 CHECK (failed_attempts >= 0),
  locked_until TIMESTAMPTZ,
  session_version INTEGER NOT NULL DEFAULT 0 CHECK (session_version >= 0),
  last_login_at TIMESTAMPTZ,
  last_login_ip VARCHAR(45),
  password_changed_at TIMESTAMPTZ,
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'suspended')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX uq_users_email ON users (email);
CREATE INDEX idx_users_role ON users (role);
CREATE INDEX idx_users_locked ON users (locked_until);

CREATE TABLE email_otps (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  otp_hash CHAR(64) NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  used_at TIMESTAMPTZ,
  ip_address VARCHAR(45),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX idx_otp_user ON email_otps (user_id, created_at);
CREATE INDEX idx_otp_expiry ON email_otps (expires_at);

CREATE TABLE password_resets (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash CHAR(64) NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  used_at TIMESTAMPTZ,
  ip_address VARCHAR(45),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX uq_reset_token ON password_resets (token_hash);
CREATE INDEX idx_reset_user ON password_resets (user_id, created_at);
CREATE INDEX idx_reset_expiry ON password_resets (expires_at);

CREATE TABLE user_security_questions (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  slot SMALLINT NOT NULL CHECK (slot BETWEEN 1 AND 3),
  question_key VARCHAR(40) NOT NULL,
  answer_hash VARCHAR(255) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX uq_usq_user_slot ON user_security_questions (user_id, slot);
CREATE UNIQUE INDEX uq_usq_user_question ON user_security_questions (user_id, question_key);

CREATE TABLE security_events (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  event_type VARCHAR(40) NOT NULL,
  user_id BIGINT REFERENCES users(id) ON DELETE SET NULL,
  email_tried VARCHAR(254),
  ip_address VARCHAR(45) NOT NULL,
  user_agent VARCHAR(255),
  details VARCHAR(255),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX idx_events_type_time ON security_events (event_type, created_at);
CREATE INDEX idx_events_ip_time ON security_events (ip_address, created_at);
CREATE INDEX idx_events_user_time ON security_events (user_id, created_at);
CREATE INDEX idx_events_time ON security_events (created_at);

CREATE TABLE profiles (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  photo_url VARCHAR(255),
  bio VARCHAR(600),
  birthdate DATE,
  gender TEXT CHECK (gender IN ('male', 'female', 'other', 'prefer_not_to_say')),
  phone VARCHAR(20),
  address_line VARCHAR(160),
  province VARCHAR(80),
  postal_code VARCHAR(10),
  school VARCHAR(120),
  grade_level VARCHAR(40),
  course VARCHAR(120),
  education VARCHAR(80),
  experience_years SMALLINT CHECK (experience_years >= 0),
  show_phone BOOLEAN NOT NULL DEFAULT FALSE,
  show_address BOOLEAN NOT NULL DEFAULT FALSE,
  headline VARCHAR(120),
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'away', 'accepting', 'not_accepting')),
  format TEXT CHECK (format IN ('online', 'in_person', 'both')),
  area_barangay VARCHAR(80),
  area_city VARCHAR(80) NOT NULL DEFAULT 'Cabadbaran City',
  coarse_geohash VARCHAR(12),
  rate_centavos INTEGER CHECK (rate_centavos >= 0),
  budget_min_centavos INTEGER CHECK (budget_min_centavos >= 0),
  budget_max_centavos INTEGER CHECK (budget_max_centavos >= 0),
  currency CHAR(3) NOT NULL DEFAULT 'PHP',
  style_tags JSONB,
  goal_tags JSONB,
  completeness SMALLINT NOT NULL DEFAULT 0 CHECK (completeness BETWEEN 0 AND 100),
  onboarding_step SMALLINT NOT NULL DEFAULT 1 CHECK (onboarding_step >= 1),
  onboarding_completed_at TIMESTAMPTZ,
  verified_at TIMESTAMPTZ,
  response_time_mins INTEGER CHECK (response_time_mins >= 0),
  last_active_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX uq_profiles_user ON profiles (user_id);
CREATE INDEX idx_profiles_search ON profiles (completeness, onboarding_completed_at);

CREATE TABLE subjects (
  id VARCHAR(40) PRIMARY KEY,
  name VARCHAR(80) NOT NULL,
  category VARCHAR(80) NOT NULL
);
CREATE INDEX idx_subjects_category ON subjects (category);

CREATE TABLE profile_subjects (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  profile_id BIGINT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  subject_id VARCHAR(40) NOT NULL REFERENCES subjects(id) ON DELETE RESTRICT,
  level TEXT NOT NULL CHECK (level IN ('elementary', 'high_school', 'senior_high', 'college', 'adult')),
  kind TEXT NOT NULL CHECK (kind IN ('teach', 'need'))
);
CREATE UNIQUE INDEX uq_profile_subject ON profile_subjects (profile_id, subject_id, kind, level);
CREATE INDEX idx_profile_subjects_profile ON profile_subjects (profile_id);

CREATE TABLE availability_slots (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  profile_id BIGINT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  day_of_week SMALLINT NOT NULL,
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  timezone VARCHAR(40) NOT NULL DEFAULT 'Asia/Manila',
  CONSTRAINT chk_availability_day CHECK (day_of_week BETWEEN 1 AND 7),
  CONSTRAINT chk_availability_time CHECK (start_time < end_time)
);
CREATE UNIQUE INDEX uq_availability ON availability_slots (profile_id, day_of_week, start_time, end_time);
CREATE INDEX idx_availability_profile ON availability_slots (profile_id);

CREATE TABLE match_requests (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  from_user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  to_user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  subject_id VARCHAR(40) REFERENCES subjects(id) ON DELETE SET NULL,
  message VARCHAR(500),
  preferred_slots JSONB,
  format TEXT CHECK (format IN ('online', 'in_person', 'both')),
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'accepted', 'declined', 'cancelled', 'expired')),
  pending_key VARCHAR(80),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  responded_at TIMESTAMPTZ,
  expires_at TIMESTAMPTZ NOT NULL,
  CONSTRAINT chk_requests_not_self CHECK (from_user_id <> to_user_id)
);
CREATE UNIQUE INDEX uq_requests_pending ON match_requests (pending_key);
CREATE UNIQUE INDEX uq_requests_pending_pair
  ON match_requests (LEAST(from_user_id, to_user_id), GREATEST(from_user_id, to_user_id))
  WHERE status = 'pending';
CREATE INDEX idx_requests_to ON match_requests (to_user_id, status, created_at);
CREATE INDEX idx_requests_from ON match_requests (from_user_id, status, created_at);
CREATE INDEX idx_requests_expiry ON match_requests (status, expires_at);

CREATE TABLE conversations (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  request_id BIGINT NOT NULL REFERENCES match_requests(id) ON DELETE CASCADE,
  user_a_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  user_b_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('locked', 'active', 'blocked', 'archived')),
  last_message_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT chk_conversations_not_self CHECK (user_a_id <> user_b_id)
);
CREATE UNIQUE INDEX uq_conversations_request ON conversations (request_id);
CREATE INDEX idx_conversations_user_a ON conversations (user_a_id, last_message_at);
CREATE INDEX idx_conversations_user_b ON conversations (user_b_id, last_message_at);

CREATE TABLE messages (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id BIGINT REFERENCES users(id) ON DELETE SET NULL,
  type TEXT NOT NULL DEFAULT 'text'
    CHECK (type IN ('text', 'system', 'session_proposal', 'voice', 'call_event')),
  body TEXT,
  media_url VARCHAR(255),
  metadata JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  read_at TIMESTAMPTZ
);
CREATE INDEX idx_messages_conversation ON messages (conversation_id, created_at);
CREATE INDEX idx_messages_unread ON messages (conversation_id, read_at);

CREATE TABLE session_proposals (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  conversation_id BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  proposed_by BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  starts_at TIMESTAMPTZ NOT NULL,
  duration_mins SMALLINT NOT NULL,
  format TEXT NOT NULL CHECK (format IN ('online', 'in_person', 'both')),
  location_text VARCHAR(200),
  note VARCHAR(500),
  status TEXT NOT NULL DEFAULT 'proposed'
    CHECK (status IN ('proposed', 'accepted', 'declined', 'rescheduled', 'completed', 'cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  responded_at TIMESTAMPTZ,
  CONSTRAINT chk_sessions_duration CHECK (duration_mins IN (30, 60, 90, 120))
);
CREATE INDEX idx_sessions_conversation ON session_proposals (conversation_id, starts_at);

CREATE TABLE reports (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  reporter_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reported_user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reason TEXT NOT NULL
    CHECK (reason IN ('harassment', 'spam', 'impersonation', 'inappropriate', 'no_show', 'other')),
  details VARCHAR(1000),
  conversation_id BIGINT REFERENCES conversations(id) ON DELETE SET NULL,
  status TEXT NOT NULL DEFAULT 'open'
    CHECK (status IN ('open', 'resolved', 'dismissed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  reviewed_at TIMESTAMPTZ,
  CONSTRAINT chk_reports_not_self CHECK (reporter_id <> reported_user_id)
);
CREATE INDEX idx_reports_reported ON reports (reported_user_id, status, created_at);
CREATE INDEX idx_reports_reporter ON reports (reporter_id, created_at);

CREATE TABLE blocks (
  blocker_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  blocked_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (blocker_id, blocked_id),
  CONSTRAINT chk_blocks_not_self CHECK (blocker_id <> blocked_id)
);
CREATE INDEX idx_blocks_blocked ON blocks (blocked_id, created_at);

CREATE TABLE analytics_events (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT REFERENCES users(id) ON DELETE SET NULL,
  name VARCHAR(60) NOT NULL,
  payload JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX idx_analytics_name_time ON analytics_events (name, created_at);
CREATE INDEX idx_analytics_user_time ON analytics_events (user_id, created_at);

CREATE TABLE notifications (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type VARCHAR(40) NOT NULL,
  payload JSONB,
  read_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX idx_notifications_user ON notifications (user_id, read_at, created_at);

CREATE TABLE refresh_tokens (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_digest CHAR(64) NOT NULL,
  jti UUID NOT NULL,
  family_id UUID NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  rotated_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ,
  replacement_digest CHAR(64),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE UNIQUE INDEX uq_refresh_token_digest ON refresh_tokens (token_digest);
CREATE UNIQUE INDEX uq_refresh_jti ON refresh_tokens (jti);
CREATE INDEX idx_refresh_user ON refresh_tokens (user_id);
CREATE INDEX idx_refresh_family ON refresh_tokens (family_id);
