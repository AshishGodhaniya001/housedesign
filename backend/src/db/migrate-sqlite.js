require("dotenv").config();

const path = require("path");
const Database = require("better-sqlite3");
const crypto = require("crypto");
const { getPool, closePool } = require("./pool");

function timestamp(value) {
  const date = value ? new Date(value) : new Date();
  return Number.isNaN(date.getTime()) ? new Date() : date;
}

function parseArray(value) {
  const result = JSON.parse(value || "[]");
  if (!Array.isArray(result) || result.some((entry) => !entry || typeof entry !== "object" || Array.isArray(entry))) {
    throw new Error("layout fields must be JSON arrays of objects");
  }
  return result;
}

async function migrateSqlite(sqlitePath = process.env.SQLITE_DB_PATH || path.join(__dirname, "..", "..", "data", "planner.db")) {
  if (process.env.MIGRATION_DATABASE_URL) process.env.DATABASE_URL = process.env.MIGRATION_DATABASE_URL;
  const sqlite = new Database(sqlitePath, { readonly: true, fileMustExist: true });
  const target = getPool();
  let usersImported = 0;
  let usersMapped = 0;
  let layoutsImported = 0;
  let layoutsSkipped = 0;
  try {
    const userColumns = new Set(sqlite.prepare("PRAGMA table_info(users)").all().map((row) => row.name));
    if (!userColumns.has("id") || !userColumns.has("email") || !userColumns.has("password_hash") || !userColumns.has("salt")) {
      throw new Error("SQLite users table does not match the supported planner schema");
    }
    const layoutColumns = new Set(sqlite.prepare("PRAGMA table_info(layouts)").all().map((row) => row.name));
    for (const required of ["id", "name", "floors", "rooms_json", "structures_json"]) {
      if (!layoutColumns.has(required)) throw new Error(`SQLite layouts table is missing ${required}`);
    }
    if (!layoutColumns.has("user_id")) throw new Error("SQLite layouts table needs user_id; run the legacy app schema migration first");

    const users = sqlite.prepare("SELECT id, name, email, password_hash, salt, created_at FROM users ORDER BY id").all();
    for (const oldUser of users) {
      const sourceId = String(oldUser.id);
      const mapped = await target.query(
        "SELECT target_id FROM sqlite_import_map WHERE source_table = 'users' AND source_id = $1",
        [sourceId],
      );
      if (mapped.rowCount) continue;
      const targetUser = await target.query("SELECT id FROM users WHERE email = $1 AND deleted_at IS NULL", [oldUser.email]);
      const id = targetUser.rows[0]?.id || crypto.randomUUID();
      if (targetUser.rowCount) {
        usersMapped++;
      } else {
        await target.query(
          `INSERT INTO users (id, name, email, password_hash, password_algorithm, password_salt, created_at)
           VALUES ($1, $2, $3, $4, 'pbkdf2-sha512-legacy', $5, $6)`,
          [id, oldUser.name || "Planner User", oldUser.email, oldUser.password_hash, oldUser.salt, timestamp(oldUser.created_at)],
        );
        usersImported++;
      }
      await target.query(
        "INSERT INTO sqlite_import_map (source_table, source_id, target_id) VALUES ('users', $1, $2)",
        [sourceId, id],
      );
    }

    const layouts = sqlite.prepare("SELECT id, user_id, name, floors, rooms_json, structures_json, created_at, updated_at FROM layouts ORDER BY id").all();
    for (const oldLayout of layouts) {
      const sourceId = String(oldLayout.id);
      const mapped = await target.query(
        "SELECT target_id FROM sqlite_import_map WHERE source_table = 'layouts' AND source_id = $1",
        [sourceId],
      );
      if (mapped.rowCount) continue;
      const owner = oldLayout.user_id == null ? null : await target.query(
        "SELECT target_id FROM sqlite_import_map WHERE source_table = 'users' AND source_id = $1",
        [String(oldLayout.user_id)],
      );
      if (!owner?.rowCount) {
        layoutsSkipped++;
        continue;
      }
      let rooms;
      let structures;
      try {
        rooms = parseArray(oldLayout.rooms_json);
        structures = parseArray(oldLayout.structures_json);
      } catch {
        layoutsSkipped++;
        continue;
      }
      const id = crypto.randomUUID();
      const name = String(oldLayout.name || "Untitled Layout").trim().slice(0, 160) || "Untitled Layout";
      const floors = Math.min(100, Math.max(1, Math.trunc(Number(oldLayout.floors) || 1)));
      const data = { schema_version: 1, rooms, structures };
      const createdAt = timestamp(oldLayout.created_at);
      const updatedAt = timestamp(oldLayout.updated_at || oldLayout.created_at);
      await target.query("BEGIN");
      try {
        await target.query(
          `INSERT INTO layouts (id, user_id, name, floors, data, schema_version, created_at, updated_at)
           VALUES ($1, $2, $3, $4, $5::jsonb, 1, $6, $7)`,
          [id, owner.rows[0].target_id, name, floors, JSON.stringify(data), createdAt, updatedAt],
        );
        await target.query(
          `INSERT INTO layout_versions (layout_id, version, name, floors, data, schema_version, created_at)
           VALUES ($1, 1, $2, $3, $4::jsonb, 1, $5)`,
          [id, name, floors, JSON.stringify(data), updatedAt],
        );
        await target.query(
          "INSERT INTO sqlite_import_map (source_table, source_id, target_id) VALUES ('layouts', $1, $2)",
          [sourceId, id],
        );
        await target.query("COMMIT");
        layoutsImported++;
      } catch (error) {
        await target.query("ROLLBACK");
        throw error;
      }
    }

    const summary = { usersImported, usersMapped, layoutsImported, layoutsSkipped };
    process.stdout.write(`${JSON.stringify(summary)}\n`);
    return summary;
  } finally {
    sqlite.close();
    await closePool();
  }
}

if (require.main === module) {
  if (!process.env.DATABASE_URL) throw new Error("DATABASE_URL is required");
  migrateSqlite(process.argv[2]).catch((error) => {
    console.error(`SQLite import failed: ${error.message}`);
    process.exitCode = 1;
  });
}

module.exports = { migrateSqlite };
