require("dotenv").config();

const { Pool } = require("pg");
const logger = require("pino")({ level: process.env.LOG_LEVEL || "info" });

let pool;

function getPool() {
  if (pool) return pool;
  if (!process.env.DATABASE_URL) {
    throw new Error("DATABASE_URL is required for PostgreSQL mode");
  }

  const sslMode = String(process.env.DATABASE_SSL || "require").toLowerCase();
  if (!["disable", "require", "verify-full"].includes(sslMode)) {
    throw new Error("DATABASE_SSL must be disable, require, or verify-full");
  }
  const max = Number(process.env.PG_POOL_MAX || 5);
  if (!Number.isInteger(max) || max < 1 || max > 20) {
    throw new Error("PG_POOL_MAX must be an integer from 1 to 20");
  }
  const ssl = sslMode === "disable" ? false : { rejectUnauthorized: true };

  pool = new Pool({
    connectionString: process.env.DATABASE_URL,
    ssl,
    max,
    idleTimeoutMillis: 10_000,
    connectionTimeoutMillis: 5_000,
    allowExitOnIdle: process.env.NODE_ENV === "test",
    application_name: "royalnest-planner-api",
  });
  pool.on("error", (error) => {
    // Do not print query data or credentials from provider error objects.
    logger.error({ event: "pg_pool_error", code: error.code }, "PostgreSQL pool error");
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
