const crypto = require("crypto");
const fs = require("fs");
const path = require("path");
const { getPool, closePool } = require("./pool");

function useMigrationConnection() {
  if (process.env.MIGRATION_DATABASE_URL) process.env.DATABASE_URL = process.env.MIGRATION_DATABASE_URL;
}

const migrationsDir = path.join(__dirname, "..", "..", "migrations");
const migrationPattern = /^([0-9]{3})_[a-z0-9_]+\.sql$/;

function readMigrations() {
  return fs.readdirSync(migrationsDir)
    .filter((name) => migrationPattern.test(name))
    .sort()
    .map((name) => {
      const sql = fs.readFileSync(path.join(migrationsDir, name), "utf8").replace(/\r\n/g, "\n");
      return { name, sql, checksum: crypto.createHash("sha256").update(sql).digest("hex") };
    });
}

async function ensureTracker(client) {
  await client.query(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      version text PRIMARY KEY,
      checksum char(64) NOT NULL,
      applied_at timestamptz NOT NULL DEFAULT now()
    )
  `);
}

async function getStatus(client) {
  await ensureTracker(client);
  const result = await client.query("SELECT version, checksum FROM schema_migrations ORDER BY version");
  const applied = new Map(result.rows.map((row) => [row.version, row.checksum.trim()]));
  const migrations = readMigrations();
  const currentNames = new Set(migrations.map((migration) => migration.name));
  const statuses = migrations.map((migration) => ({
    version: migration.name,
    status: !applied.has(migration.name)
      ? "pending"
      : applied.get(migration.name) === migration.checksum ? "applied" : "checksum-mismatch",
  }));
  for (const version of applied.keys()) {
    if (!currentNames.has(version)) statuses.push({ version, status: "missing-file" });
  }
  return statuses;
}

async function migrate() {
  useMigrationConnection();
  const pool = getPool();
  const client = await pool.connect();
  let lockAcquired = false;
  try {
    await ensureTracker(client);
    await client.query("SELECT pg_advisory_lock(hashtext('royalnest-schema-migrations')::bigint)");
    lockAcquired = true;
    const migrations = readMigrations();
    const currentNames = new Set(migrations.map((migration) => migration.name));
    const appliedResult = await client.query("SELECT version, checksum FROM schema_migrations");
    for (const applied of appliedResult.rows) {
      if (!currentNames.has(applied.version)) throw new Error(`Applied migration file is missing: ${applied.version}`);
      const disk = migrations.find((migration) => migration.name === applied.version);
      if (applied.checksum.trim() !== disk.checksum) throw new Error(`Applied migration was modified: ${applied.version}`);
    }
    for (const migration of migrations) {
      await client.query("BEGIN");
      try {
        const prior = await client.query(
          "SELECT checksum FROM schema_migrations WHERE version = $1",
          [migration.name],
        );
        if (prior.rowCount) {
          if (prior.rows[0].checksum.trim() !== migration.checksum) {
            throw new Error(`Applied migration was modified: ${migration.name}`);
          }
          await client.query("COMMIT");
          continue;
        }
        await client.query(migration.sql);
        await client.query(
          "INSERT INTO schema_migrations (version, checksum) VALUES ($1, $2)",
          [migration.name, migration.checksum],
        );
        await client.query("COMMIT");
        process.stdout.write(`applied ${migration.name}\n`);
      } catch (error) {
        await client.query("ROLLBACK");
        throw error;
      }
    }
  } finally {
    try {
      if (lockAcquired) await client.query("SELECT pg_advisory_unlock(hashtext('royalnest-schema-migrations')::bigint)");
    } finally {
      client.release();
      await closePool();
    }
  }
}

async function status() {
  useMigrationConnection();
  const pool = getPool();
  const client = await pool.connect();
  try {
    const results = await getStatus(client);
    for (const item of results) process.stdout.write(`${item.status.padEnd(18)} ${item.version}\n`);
    if (results.some((item) => item.status === "checksum-mismatch" || item.status === "missing-file")) process.exitCode = 1;
  } finally {
    client.release();
    await closePool();
  }
}

if (require.main === module) {
  (process.argv.includes("--status") ? status() : migrate())
    .catch((error) => {
      console.error(`migration failed: ${error.message}`);
      process.exitCode = 1;
    });
}

module.exports = { getStatus, migrate, readMigrations };
