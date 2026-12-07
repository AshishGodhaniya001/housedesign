const projectRepo = {
  async listByOwner(client, userId) {
    const result = await client.query(
      `SELECT id, user_id, name, created_at, updated_at FROM projects
       WHERE user_id = $1 AND deleted_at IS NULL ORDER BY updated_at DESC, id DESC`,
      [userId],
    );
    return result.rows;
  },

  async create(client, { userId, name }) {
    const result = await client.query(
      `INSERT INTO projects (user_id, name) VALUES ($1, $2)
       RETURNING id, user_id, name, created_at, updated_at`,
      [userId, name],
    );
    return result.rows[0];
  },

  async findOwnedActive(client, id, userId) {
    const result = await client.query(
      "SELECT id FROM projects WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL",
      [id, userId],
    );
    return result.rows[0] || null;
  },

  async softDelete(client, { id, userId }) {
    const result = await client.query(
      `UPDATE projects SET deleted_at = now()
       WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL RETURNING id`,
      [id, userId],
    );
    if (result.rowCount) {
      await client.query(
        `UPDATE layouts SET deleted_at = now()
         WHERE project_id = $1 AND user_id = $2 AND deleted_at IS NULL`,
        [id, userId],
      );
    }
    return result.rowCount > 0;
  },
};

module.exports = projectRepo;
