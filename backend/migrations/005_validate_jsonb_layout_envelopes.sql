-- Enforce the versioned layout envelope even for writes outside the API.
ALTER TABLE layouts
  ADD CONSTRAINT layouts_data_envelope_check CHECK (
    jsonb_typeof(data->'schema_version') = 'number'
    AND (data->>'schema_version')::integer = schema_version
    AND jsonb_typeof(data->'rooms') = 'array'
    AND jsonb_typeof(data->'structures') = 'array'
  );

ALTER TABLE layout_versions
  ADD CONSTRAINT layout_versions_data_envelope_check CHECK (
    jsonb_typeof(data->'schema_version') = 'number'
    AND (data->>'schema_version')::integer = schema_version
    AND jsonb_typeof(data->'rooms') = 'array'
    AND jsonb_typeof(data->'structures') = 'array'
  );
