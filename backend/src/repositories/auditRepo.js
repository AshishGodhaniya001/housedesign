const auditRepo = {
  async write(client, { actorUserId = null, action, entityType, entityId = null, requestId = null, metadata = {} }) {
    await client.query(
      `INSERT INTO audit_logs (actor_user_id, action, entity_type, entity_id, request_id, metadata)
       VALUES ($1, $2, $3, $4, $5, $6::jsonb)`,
      [actorUserId, action, entityType, entityId, requestId, JSON.stringify(metadata)],
    );
  },
};

module.exports = auditRepo;
