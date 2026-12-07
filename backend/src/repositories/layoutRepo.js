const { withTransaction } = require("../db/transaction");

const fields = `id, user_id, name, floors, data, schema_version, current_version,
  created_at, updated_at`;

function toLegacyResponse(row) {
  if (!row) return null;
  return {
    id: row.id,
    userId: row.user_id,
    name: row.name,
    floors: row.floors,
    rooms: row.data.rooms,
    structures: row.data.structures,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

async function create({ userId, name, floors, data, schemaVersion, projectId = null }) {
  return withTransaction(async (client) => {
    if (projectId && !await require("./projectRepo").findOwnedActive(client, projectId, userId)) {
      const error = new Error("Project not found");
      error.statusCode = 404;
      throw error;
    }
    const result = await client.query(
      `INSERT INTO layouts (user_id, project_id, name, floors, data, schema_version)
       VALUES ($1, $2, $3, $4, $5::jsonb, $6) RETURNING ${fields}`,
      [userId, projectId, name, floors, JSON.stringify(data), schemaVersion],
    );
    const layout = result.rows[0];
    await client.query(
      `INSERT INTO layout_versions (layout_id, version, name, floors, data, schema_version)
       VALUES ($1, 1, $2, $3, $4::jsonb, $5)`,
      [layout.id, layout.name, layout.floors, JSON.stringify(layout.data), layout.schema_version],
    );
    return toLegacyResponse(layout);
  });
}

async function listByOwner(userId) {
  const { getPool } = require("../db/pool");
  const result = await getPool().query(
    `SELECT ${fields}, jsonb_array_length(data->'rooms') AS rooms_count,
            jsonb_array_length(data->'structures') AS structures_count
     FROM layouts WHERE user_id = $1 AND deleted_at IS NULL
     ORDER BY updated_at DESC, id DESC`,
    [userId],
  );
  return result.rows.map((row) => ({
    id: row.id, userId: row.user_id, name: row.name, floors: row.floors,
    roomsCount: row.rooms_count, structuresCount: row.structures_count,
    createdAt: row.created_at, updatedAt: row.updated_at,
  }));
}

async function findByOwner(id, userId, client) {
  const db = client || require("../db/pool").getPool();
  const result = await db.query(
    `SELECT ${fields} FROM layouts
     WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL`,
    [id, userId],
  );
  return toLegacyResponse(result.rows[0]);
}

async function update({ id, userId, name, floors, data, schemaVersion }) {
  return withTransaction(async (client) => {
    const result = await client.query(
      `UPDATE layouts SET name = $1, floors = $2, data = $3::jsonb,
         schema_version = $4, current_version = current_version + 1
       WHERE id = $5 AND user_id = $6 AND deleted_at IS NULL
       RETURNING ${fields}`,
      [name, floors, JSON.stringify(data), schemaVersion, id, userId],
    );
    const layout = result.rows[0];
    if (!layout) return null;
    await client.query(
      `INSERT INTO layout_versions (layout_id, version, name, floors, data, schema_version)
       VALUES ($1, $2, $3, $4, $5::jsonb, $6)`,
      [layout.id, layout.current_version, layout.name, layout.floors, JSON.stringify(layout.data), layout.schema_version],
    );
    return toLegacyResponse(layout);
  });
}

async function softDelete({ id, userId, requestId }) {
  return withTransaction(async (client) => {
    const result = await client.query(
      `UPDATE layouts SET deleted_at = now()
       WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL RETURNING id`,
      [id, userId],
    );
    if (!result.rowCount) return false;
    await require("./auditRepo").write(client, {
      actorUserId: userId, action: "layout.delete", entityType: "layout", entityId: id, requestId,
    });
    return true;
  });
}

async function listVersions({ id, userId }) {
  const { getPool } = require("../db/pool");
  const result = await getPool().query(
    `SELECT v.version, v.name, v.floors, v.schema_version,
            v.data->'rooms' AS rooms, v.data->'structures' AS structures, v.created_at
     FROM layout_versions v JOIN layouts l ON l.id = v.layout_id
     WHERE v.layout_id = $1 AND l.user_id = $2 AND l.deleted_at IS NULL
     ORDER BY v.version DESC`,
    [id, userId],
  );
  return result.rows;
}

async function restore({ id, version, userId, requestId }) {
  return withTransaction(async (client) => {
    const source = await client.query(
      `SELECT v.name, v.floors, v.data, v.schema_version
       FROM layout_versions v JOIN layouts l ON l.id = v.layout_id
       WHERE v.layout_id = $1 AND v.version = $2 AND l.user_id = $3 AND l.deleted_at IS NULL
       FOR UPDATE OF l`,
      [id, version, userId],
    );
    if (!source.rowCount) return null;
    const snapshot = source.rows[0];
    const updated = await client.query(
      `UPDATE layouts SET name = $1, floors = $2, data = $3::jsonb,
         schema_version = $4, current_version = current_version + 1
       WHERE id = $5 AND user_id = $6 AND deleted_at IS NULL
       RETURNING ${fields}`,
      [snapshot.name, snapshot.floors, JSON.stringify(snapshot.data), snapshot.schema_version, id, userId],
    );
    const layout = updated.rows[0];
    await client.query(
      `INSERT INTO layout_versions (layout_id, version, name, floors, data, schema_version)
       VALUES ($1, $2, $3, $4, $5::jsonb, $6)`,
      [layout.id, layout.current_version, layout.name, layout.floors, JSON.stringify(layout.data), layout.schema_version],
    );
    await require("./auditRepo").write(client, {
      actorUserId: userId, action: "layout.restore", entityType: "layout", entityId: id,
      requestId, metadata: { restoredVersion: version, newVersion: layout.current_version },
    });
    return toLegacyResponse(layout);
  });
}

module.exports = { create, findByOwner, listByOwner, listVersions, restore, softDelete, update };
