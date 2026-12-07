const userRepo = {
  async create(client, { name, email, passwordHash }) {
    const result = await client.query(
      `INSERT INTO users (name, email, password_hash)
       VALUES ($1, $2, $3)
       RETURNING id, name, email, created_at`,
      [name, email, passwordHash],
    );
    return result.rows[0];
  },

  async findByEmail(client, email) {
    const result = await client.query(
      `SELECT id, name, email, password_hash, password_algorithm, password_salt
       FROM users WHERE email = $1 AND deleted_at IS NULL`,
      [email],
    );
    return result.rows[0] || null;
  },

  async findActiveById(client, id) {
    const result = await client.query(
      "SELECT id, name, email FROM users WHERE id = $1 AND deleted_at IS NULL",
      [id],
    );
    return result.rows[0] || null;
  },

  async updatePassword(client, id, passwordHash) {
    await client.query(
      `UPDATE users SET password_hash = $1, password_algorithm = 'bcrypt', password_salt = NULL
       WHERE id = $2 AND deleted_at IS NULL`,
      [passwordHash, id],
    );
  },
};

module.exports = userRepo;
