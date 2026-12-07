const passwordResetRepo = {
  async createOtp(client, { userId, otpHash, expiresAt }) {
    await client.query("DELETE FROM password_resets WHERE user_id = $1 AND consumed_at IS NULL", [userId]);
    const result = await client.query(
      `INSERT INTO password_resets (user_id, otp_hash, expires_at)
       VALUES ($1, $2, $3) RETURNING id, expires_at`,
      [userId, otpHash, expiresAt],
    );
    return result.rows[0];
  },

  async findActiveForUpdate(client, userId) {
    const result = await client.query(
      `SELECT id, user_id, otp_hash, reset_token_hash, attempts, expires_at, consumed_at
       FROM password_resets WHERE user_id = $1 AND consumed_at IS NULL
       ORDER BY created_at DESC LIMIT 1 FOR UPDATE`,
      [userId],
    );
    return result.rows[0] || null;
  },

  async recordFailedAttempt(client, id) {
    await client.query(
      `UPDATE password_resets
       SET attempts = attempts + 1,
           consumed_at = CASE WHEN attempts + 1 >= 5 THEN now() ELSE consumed_at END,
           otp_hash = CASE WHEN attempts + 1 >= 5 THEN NULL ELSE otp_hash END,
           reset_token_hash = CASE WHEN attempts + 1 >= 5 THEN NULL ELSE reset_token_hash END
       WHERE id = $1 AND consumed_at IS NULL`,
      [id],
    );
  },

  async exchangeOtpForResetToken(client, id, tokenHash) {
    const result = await client.query(
      `UPDATE password_resets SET otp_hash = NULL, reset_token_hash = $2
       WHERE id = $1 AND consumed_at IS NULL RETURNING expires_at`,
      [id, tokenHash],
    );
    return result.rows[0] || null;
  },

  async consumeReset(client, id) {
    await client.query(
      `UPDATE password_resets SET otp_hash = NULL, reset_token_hash = NULL, consumed_at = now()
       WHERE id = $1 AND consumed_at IS NULL`,
      [id],
    );
  },

  async expireOtp(client, id) {
    await client.query(
      "UPDATE password_resets SET otp_hash = NULL, consumed_at = now() WHERE id = $1 AND consumed_at IS NULL",
      [id],
    );
  },

  async clearActive(userId) {
    await require("../db/pool").getPool().query(
      "DELETE FROM password_resets WHERE user_id = $1 AND consumed_at IS NULL",
      [userId],
    );
  },

  async deleteExpired(client) {
    const result = await client.query("DELETE FROM password_resets WHERE expires_at <= now()");
    return result.rowCount;
  },
};

module.exports = passwordResetRepo;
