const sessionRepo = {
  async create(client, { userId, tokenHash, expiresAt }) {
    const result = await client.query(
      `INSERT INTO sessions (user_id, token_hash, expires_at)
       VALUES ($1, $2, $3) RETURNING expires_at`,
      [userId, tokenHash, expiresAt],
    );
    return result.rows[0];
  },

  async findByTokenHash(client, tokenHash) {
    const result = await client.query(
      `SELECT s.user_id, s.expires_at, u.name, u.email
       FROM sessions s JOIN users u ON u.id = s.user_id
       WHERE s.token_hash = $1 AND s.expires_at > now() AND u.deleted_at IS NULL`,
      [tokenHash],
    );
    return result.rows[0] || null;
  },

  async deleteByTokenHash(client, tokenHash) {
    const result = await client.query("DELETE FROM sessions WHERE token_hash = $1", [tokenHash]);
    return result.rowCount > 0;
  },

  async deleteExpired(client) {
    const result = await client.query("DELETE FROM sessions WHERE expires_at <= now()");
    return result.rowCount;
  },

  async deleteForUser(client, userId) {
    await client.query("DELETE FROM sessions WHERE user_id = $1", [userId]);
  },
};

module.exports = sessionRepo;
