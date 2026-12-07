const { Pool } = require("pg");

let pool;

function getPool() {
  if (pool) return pool;
  if (!process.env.DATABASE_URL) {
    throw new Error("DATABASE_URL is required for PostgreSQL mode");
  }

  const sslMode = String(process.env.DATABASE_SSL || "require").toLowerCase();
  const ssl = sslMode === "disable"
    ? false
    : { rejectUnauthorized: sslMode === "verify-full" };

  pool = new Pool({
    connectionString: process.env.DATABASE_URL,
    ssl,
    max: Number(process.env.PG_POOL_MAX || 5),
    idleTimeoutMillis: 10_000,
    connectionTimeoutMillis: 5_000,
    allowExitOnIdle: process.env.NODE_ENV === "test",
    application_name: "royalnest-planner-api",
  });
  pool.on("error", (error) => {
    // Do not print query data or credentials from provider error objects.
    console.error(JSON.stringify({ level: "error", event: "pg_pool_error", code: error.code }));
  });
  return pool;
}

async function closePool() {
  if (!pool) return;
  const current = pool;
  pool = undefined;
  await current.end();
}

module.exports = { getPool, closePool };
