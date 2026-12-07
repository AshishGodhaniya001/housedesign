-- A consumed challenge intentionally has neither credential hash remaining.
ALTER TABLE password_resets
  DROP CONSTRAINT password_resets_single_credential;
ALTER TABLE password_resets
  ADD CONSTRAINT password_resets_single_credential CHECK (
    (consumed_at IS NULL AND num_nonnulls(otp_hash, reset_token_hash) = 1)
    OR (consumed_at IS NOT NULL AND otp_hash IS NULL AND reset_token_hash IS NULL)
  );
