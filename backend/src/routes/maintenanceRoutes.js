const crypto = require("crypto");
const { cleanupExpired } = require("../repositories/maintenanceRepo");
const { asyncHandler } = require("../middleware/security");

function matchesSecret(provided, expected) {
  if (!provided || !expected) return false;
  const left = Buffer.from(provided);
  const right = Buffer.from(expected);
  return left.length === right.length && crypto.timingSafeEqual(left, right);
}

function registerMaintenanceRoutes(app) {
  app.get("/api/cron/cleanup", asyncHandler(async (req, res) => {
    const authorization = String(req.headers.authorization || "");
    const bearer = /^Bearer\s+(.+)$/i.exec(authorization)?.[1] || "";
    if (!matchesSecret(bearer, process.env.CRON_SECRET)) return res.status(401).json({ error: "Unauthorized" });
    return res.json({ ok: true, deleted: await cleanupExpired() });
  }));
}

module.exports = { registerMaintenanceRoutes };
