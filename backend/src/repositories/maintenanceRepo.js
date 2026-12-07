const { withTransaction } = require("../db/transaction");

async function cleanupExpired() {
  return withTransaction(async (client) => {
    const sessions = await require("./sessionRepo").deleteExpired(client);
    const resets = await require("./passwordResetRepo").deleteExpired(client);
    const buckets = await client.query("DELETE FROM rate_limit_buckets WHERE expires_at <= now()");
    return { sessions, passwordResets: resets, rateLimitBuckets: buckets.rowCount };
  });
}

module.exports = { cleanupExpired };
