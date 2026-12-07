const crypto = require("crypto");
const { getPool } = require("../db/pool");
const sessionRepo = require("../repositories/sessionRepo");
const rateLimitRepo = require("../repositories/rateLimitRepo");

function sha256(value) {
  return crypto.createHash("sha256").update(value).digest("hex");
}

function asyncHandler(handler) {
  return (req, res, next) => Promise.resolve(handler(req, res, next)).catch(next);
}

async function authenticateToken(token) {
  if (!token) return null;
  return sessionRepo.findByTokenHash(getPool(), sha256(token));
}

function setAuth(req, session) {
  req.auth = { userId: session.user_id, user: { id: session.user_id, name: session.name, email: session.email } };
}

function authRequired(req, res, next) {
  const match = /^Bearer\s+(.+)$/i.exec(req.headers.authorization || "");
  if (!match || !match[1].trim()) return res.status(401).json({ error: "Missing bearer token" });
  authenticateToken(match[1].trim()).then((session) => {
    if (!session) return res.status(401).json({ error: "Session not found or expired" });
    setAuth(req, session);
    return next();
  }).catch(next);
}

function optionalAuth(req, _res, next) {
  const match = /^Bearer\s+(.+)$/i.exec(req.headers.authorization || "");
  if (!match || !match[1].trim()) return next();
  authenticateToken(match[1].trim()).then((session) => {
    if (session) setAuth(req, session);
    next();
  }).catch(next);
}

function rateLimit({ windowMs, max, scope, keyGenerator, message, error }) {
  const failureMessage = message || error || "Too many requests. Please try again later.";
  return async (req, res, next) => {
    try {
      const client = getPool();
      const resolvedScope = typeof scope === "function" ? scope(req) : scope || (keyGenerator ? keyGenerator(req) : "global");
      const keys = [sha256(`${resolvedScope}:ip:${req.ip || req.socket?.remoteAddress || "unknown"}`)];
      if (req.auth?.userId) keys.push(sha256(`${resolvedScope}:user:${req.auth.userId}`));
      for (const key of keys) {
        const result = await rateLimitRepo.consume(client, key, windowMs, max);
        if (!result.allowed) {
          res.setHeader("Retry-After", String(result.retryAfter));
          return res.status(429).json({ error: failureMessage, retryAfter: result.retryAfter });
        }
      }
      return next();
    } catch (error) {
      return next(error);
    }
  };
}

function limit(middleware) {
  return process.env.RATE_LIMIT_ENABLED === "false" ? (_req, _res, next) => next() : middleware;
}

module.exports = { asyncHandler, authRequired, limit, optionalAuth, rateLimit, sha256 };
