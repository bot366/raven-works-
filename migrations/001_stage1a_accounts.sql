-- Raven Works Stage 1a account foundation
-- Apply once to the Floot-managed PostgreSQL database.
-- No personal email addresses or credentials belong in this migration.
-- Floot's SQL runner wraps the migration in a transaction.

CREATE TABLE IF NOT EXISTS plans (
  id BIGSERIAL PRIMARY KEY,
  plan_key TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  max_file_size_bytes BIGINT NOT NULL CHECK (max_file_size_bytes > 0),
  retention_hours INTEGER NOT NULL CHECK (retention_hours > 0),
  active_storage_bytes BIGINT NOT NULL CHECK (active_storage_bytes > 0),
  max_recipients INTEGER NOT NULL CHECK (max_recipients > 0),
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO plans (
  plan_key, name, max_file_size_bytes, retention_hours,
  active_storage_bytes, max_recipients
) VALUES (
  'free', 'Free', 524288000, 24, 2147483648, 1
) ON CONFLICT (plan_key) DO NOTHING;

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS plan_id BIGINT REFERENCES plans(id),
  ADD COLUMN IF NOT EXISTS email_verified_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'pending_verification';

UPDATE users
SET plan_id = (SELECT id FROM plans WHERE plan_key = 'free')
WHERE plan_id IS NULL;

ALTER TABLE users
  ALTER COLUMN plan_id SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'users_status_check'
      AND conrelid = 'users'::regclass
  ) THEN
    ALTER TABLE users
      ADD CONSTRAINT users_status_check
      CHECK (status IN ('pending_verification', 'active', 'disabled', 'banned'));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS invitations (
  id UUID PRIMARY KEY,
  email TEXT NOT NULL,
  token_hash CHAR(64) NOT NULL UNIQUE,
  expires_at TIMESTAMPTZ NOT NULL,
  consumed_at TIMESTAMPTZ,
  created_by_user_id INTEGER NOT NULL REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (email = LOWER(BTRIM(email)))
);

CREATE INDEX IF NOT EXISTS invitations_email_expiry_idx
  ON invitations (email, expires_at)
  WHERE consumed_at IS NULL;

CREATE TABLE IF NOT EXISTS email_verification_tokens (
  id UUID PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash CHAR(64) NOT NULL UNIQUE,
  expires_at TIMESTAMPTZ NOT NULL,
  consumed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS email_verification_user_expiry_idx
  ON email_verification_tokens (user_id, expires_at DESC)
  WHERE consumed_at IS NULL;

CREATE TABLE IF NOT EXISTS auth_rate_limits (
  id BIGSERIAL PRIMARY KEY,
  operation TEXT NOT NULL,
  key_hash CHAR(64) NOT NULL,
  window_started_at TIMESTAMPTZ NOT NULL,
  count INTEGER NOT NULL CHECK (count > 0),
  expires_at TIMESTAMPTZ NOT NULL,
  UNIQUE (operation, key_hash, window_started_at)
);

CREATE INDEX IF NOT EXISTS auth_rate_limits_expiry_idx
  ON auth_rate_limits (expires_at);

CREATE TABLE IF NOT EXISTS admin_bootstrap_state (
  singleton_id SMALLINT PRIMARY KEY DEFAULT 1 CHECK (singleton_id = 1),
  consumed_at TIMESTAMPTZ,
  consumed_by_user_id INTEGER REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO admin_bootstrap_state (singleton_id)
VALUES (1)
ON CONFLICT (singleton_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS admin_audit_events (
  id BIGSERIAL PRIMARY KEY,
  actor_user_id INTEGER REFERENCES users(id),
  action TEXT NOT NULL,
  target_user_id INTEGER REFERENCES users(id),
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS admin_audit_events_created_idx
  ON admin_audit_events (created_at DESC);
