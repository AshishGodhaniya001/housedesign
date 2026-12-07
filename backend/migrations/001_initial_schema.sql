-- Initial PostgreSQL schema for RoyalNest Planner.
-- Indexes below mirror documented lookups: active email, user-owned records,
-- session authentication, active password reset, version history, and cleanup.

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS citext;

CREATE TABLE users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  email citext NOT NULL,
  password_hash text NOT NULL,
  password_algorithm text NOT NULL DEFAULT 'bcrypt'
    CHECK (password_algorithm IN ('bcrypt', 'pbkdf2-sha512-legacy')),
  password_salt text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT users_password_salt_check CHECK (
    (password_algorithm = 'bcrypt' AND password_salt IS NULL)
    OR (password_algorithm = 'pbkdf2-sha512-legacy' AND password_salt IS NOT NULL)
  )
);
-- Registration/login lookup; soft-deleted accounts may release their address.
CREATE UNIQUE INDEX users_active_email_uidx ON users (email) WHERE deleted_at IS NULL;

CREATE TABLE sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash char(64) NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
-- Auth middleware resolves a presented token hash and expired-session cleanup scans expiry.
CREATE INDEX sessions_user_idx ON sessions (user_id);
CREATE INDEX sessions_expiry_idx ON sessions (expires_at);

CREATE TABLE password_resets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  otp_hash char(64) CHECK (otp_hash IS NULL OR otp_hash ~ '^[0-9a-f]{64}$'),
  reset_token_hash char(64) CHECK (reset_token_hash IS NULL OR reset_token_hash ~ '^[0-9a-f]{64}$'),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT password_resets_single_credential CHECK (
    num_nonnulls(otp_hash, reset_token_hash) = 1
  )
);
-- Send/verify/reset invalidates older outstanding reset challenges per user.
CREATE UNIQUE INDEX password_resets_one_active_user_uidx
  ON password_resets (user_id) WHERE consumed_at IS NULL;
CREATE INDEX password_resets_expiry_idx ON password_resets (expires_at);

CREATE TABLE projects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 160),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT projects_id_user_id_unique UNIQUE (id, user_id)
);
-- Project list endpoint is scoped to an owner and ordered by recent activity.
CREATE INDEX projects_active_user_updated_idx
  ON projects (user_id, updated_at DESC) WHERE deleted_at IS NULL;

CREATE TABLE layouts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  project_id uuid,
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 160),
  floors integer NOT NULL DEFAULT 1 CHECK (floors BETWEEN 1 AND 100),
  data jsonb NOT NULL CHECK (jsonb_typeof(data) = 'object'),
  schema_version integer NOT NULL DEFAULT 1 CHECK (schema_version > 0),
  current_version integer NOT NULL DEFAULT 1 CHECK (current_version > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT layouts_project_owner_fk FOREIGN KEY (project_id, user_id)
    REFERENCES projects(id, user_id) ON DELETE CASCADE
);
-- Layout list/get/update/delete are always owner-scoped and ordered by updated_at.
CREATE INDEX layouts_active_user_updated_idx
  ON layouts (user_id, updated_at DESC, id DESC) WHERE deleted_at IS NULL;
-- Project screens list active layouts for a project.
CREATE INDEX layouts_active_project_updated_idx
  ON layouts (project_id, updated_at DESC) WHERE deleted_at IS NULL AND project_id IS NOT NULL;

CREATE TABLE layout_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  layout_id uuid NOT NULL REFERENCES layouts(id) ON DELETE CASCADE,
  version integer NOT NULL CHECK (version > 0),
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 1 AND 160),
  floors integer NOT NULL CHECK (floors BETWEEN 1 AND 100),
  data jsonb NOT NULL CHECK (jsonb_typeof(data) = 'object'),
  schema_version integer NOT NULL CHECK (schema_version > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT layout_versions_layout_version_unique UNIQUE (layout_id, version)
);
-- Version endpoint reads a single layout's versions newest-first.
CREATE INDEX layout_versions_history_idx ON layout_versions (layout_id, version DESC);

CREATE TABLE ai_generations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES users(id) ON DELETE CASCADE,
  project_id uuid,
  layout_id uuid REFERENCES layouts(id) ON DELETE SET NULL,
  prompt text NOT NULL CHECK (length(btrim(prompt)) BETWEEN 1 AND 2000),
  model text NOT NULL,
  status text NOT NULL CHECK (status IN ('pending', 'succeeded', 'failed')),
  output jsonb CHECK (output IS NULL OR jsonb_typeof(output) = 'object'),
  error_code text,
  request_id text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ai_generations_project_owner_fk FOREIGN KEY (project_id, user_id)
    REFERENCES projects(id, user_id) ON DELETE CASCADE
);
-- User activity and operations support investigations by request id.
CREATE INDEX ai_generations_user_created_idx ON ai_generations (user_id, created_at DESC);
CREATE INDEX ai_generations_request_id_idx ON ai_generations (request_id) WHERE request_id IS NOT NULL;

CREATE TABLE audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_user_id uuid REFERENCES users(id) ON DELETE SET NULL,
  action text NOT NULL CHECK (length(btrim(action)) BETWEEN 1 AND 80),
  entity_type text NOT NULL CHECK (length(btrim(entity_type)) BETWEEN 1 AND 80),
  entity_id uuid,
  request_id text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(metadata) = 'object'),
  created_at timestamptz NOT NULL DEFAULT now()
);
-- Audit timeline per actor and request-id lookup during incident review.
CREATE INDEX audit_logs_actor_created_idx ON audit_logs (actor_user_id, created_at DESC);
CREATE INDEX audit_logs_request_id_idx ON audit_logs (request_id) WHERE request_id IS NOT NULL;

-- Cross-instance rate limits are stored in PostgreSQL for serverless consistency.
CREATE TABLE rate_limit_buckets (
  bucket_key char(64) PRIMARY KEY CHECK (bucket_key ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz NOT NULL,
  request_count integer NOT NULL CHECK (request_count > 0),
  expires_at timestamptz NOT NULL
);
-- Periodic cleanup scans this expiry column.
CREATE INDEX rate_limit_buckets_expiry_idx ON rate_limit_buckets (expires_at);

CREATE FUNCTION set_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

CREATE TRIGGER users_set_updated_at BEFORE UPDATE ON users
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER password_resets_set_updated_at BEFORE UPDATE ON password_resets
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER projects_set_updated_at BEFORE UPDATE ON projects
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER layouts_set_updated_at BEFORE UPDATE ON layouts
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER ai_generations_set_updated_at BEFORE UPDATE ON ai_generations
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
