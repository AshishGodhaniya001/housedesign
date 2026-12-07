-- The unique (layout_id, version) btree already supports history scans in
-- either direction. Project-scoped list endpoints do not exist yet.
DROP INDEX layout_versions_history_idx;
DROP INDEX layouts_active_project_updated_idx;
