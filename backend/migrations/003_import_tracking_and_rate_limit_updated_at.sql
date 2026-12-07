-- Track source row mappings so the one-time SQLite importer is idempotent,
-- even after an imported account or layout is later deleted.
CREATE TABLE sqlite_import_map (
  source_table text NOT NULL CHECK (source_table IN ('users', 'layouts')),
  source_id text NOT NULL,
  target_id uuid NOT NULL,
  imported_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (source_table, source_id)
);

ALTER TABLE rate_limit_buckets ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
CREATE TRIGGER rate_limit_buckets_set_updated_at BEFORE UPDATE ON rate_limit_buckets
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
