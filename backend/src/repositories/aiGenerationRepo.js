const aiGenerationRepo = {
  async start(client, { userId = null, prompt, model, requestId }) {
    const result = await client.query(
      `INSERT INTO ai_generations (user_id, prompt, model, status, request_id)
       VALUES ($1, $2, $3, 'pending', $4) RETURNING id`,
      [userId, prompt, model, requestId],
    );
    return result.rows[0].id;
  },

  async finish(client, { id, status, output = null, errorCode = null }) {
    await client.query(
      `UPDATE ai_generations SET status = $2, output = $3::jsonb, error_code = $4
       WHERE id = $1`,
      [id, status, output === null ? null : JSON.stringify(output), errorCode],
    );
  },
};

module.exports = aiGenerationRepo;
