const crypto = require("crypto");
const bcrypt = require("bcryptjs");
const { withTransaction } = require("../db/transaction");
const { getPool } = require("../db/pool");
const userRepo = require("../repositories/userRepo");
const sessionRepo = require("../repositories/sessionRepo");
const resetRepo = require("../repositories/passwordResetRepo");
const auditRepo = require("../repositories/auditRepo");
const { sendPasswordResetOtp } = require("../services/mailer");
const { asyncHandler, authRequired, limit, rateLimit, sha256 } = require("../middleware/security");

const SESSION_TTL_DAYS = 30;
const OTP_TTL_MS = 10 * 60_000;
const authIpLimit = limit(rateLimit({ scope: "auth", windowMs: 60_000, max: 10, message: "Too many attempts. Please wait a minute and try again." }));

function normalizeEmail(value) {
  return typeof value === "string" ? value.trim().toLowerCase() : "";
}

function validEmail(value) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);
}

function publicUser(user) {
  return { id: user.id, name: user.name, email: user.email };
}

async function createSession(client, userId) {
  const token = crypto.randomBytes(48).toString("hex");
  const expiresAt = new Date(Date.now() + SESSION_TTL_DAYS * 86_400_000);
  await sessionRepo.create(client, { userId, tokenHash: sha256(token), expiresAt });
  return { token, expiresAt: expiresAt.toISOString() };
}

function verifyLegacyPassword(password, user) {
  const actual = crypto.pbkdf2Sync(password, user.password_salt, 100_000, 64, "sha512");
  const expected = Buffer.from(user.password_hash, "hex");
  return expected.length === actual.length && crypto.timingSafeEqual(actual, expected);
}

function hashOtp(code) {
  const secret = process.env.OTP_HASH_SECRET;
  if (!secret && process.env.NODE_ENV === "production") throw new Error("OTP_HASH_SECRET is required in production");
  return crypto.createHmac("sha256", secret || "dev-only-otp-hash-secret").update(code).digest("hex");
}

function registerAuthRoutes(app) {
  app.post("/api/auth/register", authIpLimit, asyncHandler(async (req, res) => {
    const name = typeof req.body?.name === "string" && req.body.name.trim() ? req.body.name.trim() : "Planner User";
    const email = normalizeEmail(req.body?.email);
    const password = typeof req.body?.password === "string" ? req.body.password : "";
    if (!validEmail(email)) return res.status(400).json({ error: "Valid email is required" });
    if (password.trim().length < 6) return res.status(400).json({ error: "Password must be at least 6 characters" });
    if (name.length > 120) return res.status(400).json({ error: "Name is too long" });
    try {
      const result = await withTransaction(async (client) => {
        const user = await userRepo.create(client, { name, email, passwordHash: await bcrypt.hash(password, 12) });
        const session = await createSession(client, user.id);
        await auditRepo.write(client, { actorUserId: user.id, action: "auth.register", entityType: "user", entityId: user.id, requestId: req.id });
        return { user, session };
      });
      return res.status(201).json({ token: result.session.token, expiresAt: result.session.expiresAt, user: publicUser(result.user) });
    } catch (error) {
      if (error.code === "23505") return res.status(409).json({ error: "Email already registered" });
      throw error;
    }
  }));

  app.post("/api/auth/login", authIpLimit, asyncHandler(async (req, res) => {
    const email = normalizeEmail(req.body?.email);
    const password = typeof req.body?.password === "string" ? req.body.password : "";
    if (!validEmail(email) || !password) return res.status(400).json({ error: "Email and password are required" });
    const user = await userRepo.findByEmail(getPool(), email);
    if (!user) return res.status(401).json({ error: "Invalid credentials" });
    const passwordValid = user.password_algorithm === "bcrypt"
      ? await bcrypt.compare(password, user.password_hash)
      : verifyLegacyPassword(password, user);
    if (!passwordValid) return res.status(401).json({ error: "Invalid credentials" });
    const session = await withTransaction(async (client) => {
      if (user.password_algorithm !== "bcrypt") await userRepo.updatePassword(client, user.id, await bcrypt.hash(password, 12));
      const created = await createSession(client, user.id);
      await auditRepo.write(client, { actorUserId: user.id, action: "auth.login", entityType: "user", entityId: user.id, requestId: req.id });
      return created;
    });
    return res.json({ token: session.token, expiresAt: session.expiresAt, user: publicUser(user) });
  }));

  app.post("/api/auth/forgot-password/send-otp", limit(rateLimit({
    scope: (req) => `reset-send:${normalizeEmail(req.body?.email)}`,
    windowMs: 600_000, max: 3,
    message: "Too many requests for this email. Please wait before trying again.",
  })), asyncHandler(async (req, res) => {
    const email = normalizeEmail(req.body?.email);
    if (!validEmail(email)) return res.status(400).json({ error: "Valid email is required" });
    const user = await userRepo.findByEmail(getPool(), email);
    if (!user) return res.status(404).json({ error: "Email not found" });
    const otp = String(crypto.randomInt(100_000, 1_000_000));
    const expiresAt = new Date(Date.now() + OTP_TTL_MS);
    await withTransaction((client) => resetRepo.createOtp(client, { userId: user.id, otpHash: hashOtp(otp), expiresAt }));
    try {
      const deliveryMode = await sendPasswordResetOtp(user.email, otp);
      return res.json({ ok: true, email: user.email, expiresAt: expiresAt.toISOString(), deliveryMode, message: deliveryMode === "smtp" || deliveryMode === "test" ? "OTP sent to your email." : "SMTP is not configured; configure SMTP to receive the code." });
    } catch (error) {
      await resetRepo.clearActive(user.id);
      throw error;
    }
  }));

  app.post("/api/auth/forgot-password/verify-otp", limit(rateLimit({
    scope: (req) => `reset-verify:${normalizeEmail(req.body?.email)}`,
    windowMs: 600_000, max: 10,
    message: "Too many requests for this email. Please wait before trying again.",
  })), asyncHandler(async (req, res) => {
    const email = normalizeEmail(req.body?.email);
    const otp = typeof req.body?.otp === "string" ? req.body.otp.trim() : "";
    if (!validEmail(email)) return res.status(400).json({ error: "Valid email is required" });
    if (!/^\d{6}$/.test(otp)) return res.status(400).json({ error: "Enter a valid 6-digit OTP" });
    const user = await userRepo.findByEmail(getPool(), email);
    if (!user) return res.status(404).json({ error: "Email not found" });
    const outcome = await withTransaction(async (client) => {
      const record = await resetRepo.findActiveForUpdate(client, user.id);
      if (!record || !record.otp_hash || record.attempts >= 5) return { error: "Invalid OTP" };
      if (new Date(record.expires_at).getTime() <= Date.now()) {
        await resetRepo.expireOtp(client, record.id);
        return { error: "OTP expired" };
      }
      if (!crypto.timingSafeEqual(Buffer.from(hashOtp(otp)), Buffer.from(record.otp_hash))) {
        await resetRepo.recordFailedAttempt(client, record.id);
        return { error: "Invalid OTP" };
      }
      const resetToken = crypto.randomBytes(32).toString("hex");
      const exchanged = await resetRepo.exchangeOtpForResetToken(client, record.id, sha256(resetToken));
      return { resetToken, expiresAt: exchanged.expires_at };
    });
    if (outcome.error) return res.status(401).json({ error: outcome.error });
    return res.json({ ok: true, email: user.email, resetToken: outcome.resetToken, expiresAt: outcome.expiresAt, message: "Email verified. You can now set a new password." });
  }));

  app.post("/api/auth/forgot-password/reset", limit(rateLimit({
    scope: (req) => `reset-complete:${normalizeEmail(req.body?.email)}`,
    windowMs: 600_000, max: 5,
    message: "Too many requests for this email. Please wait before trying again.",
  })), asyncHandler(async (req, res) => {
    const email = normalizeEmail(req.body?.email);
    const resetToken = typeof req.body?.resetToken === "string" ? req.body.resetToken.trim() : "";
    const newPassword = typeof req.body?.newPassword === "string" ? req.body.newPassword : "";
    if (!validEmail(email)) return res.status(400).json({ error: "Valid email is required" });
    if (!resetToken) return res.status(400).json({ error: "Verification is required first" });
    if (newPassword.trim().length < 6) return res.status(400).json({ error: "New password must be at least 6 characters" });
    const user = await userRepo.findByEmail(getPool(), email);
    if (!user) return res.status(404).json({ error: "Email not found" });
    const updated = await withTransaction(async (client) => {
      const record = await resetRepo.findActiveForUpdate(client, user.id);
      if (!record || !record.reset_token_hash || !crypto.timingSafeEqual(Buffer.from(sha256(resetToken)), Buffer.from(record.reset_token_hash))) return false;
      if (new Date(record.expires_at).getTime() <= Date.now()) {
        await resetRepo.consumeReset(client, record.id);
        return false;
      }
      await userRepo.updatePassword(client, user.id, await bcrypt.hash(newPassword, 12));
      await sessionRepo.deleteForUser(client, user.id);
      await resetRepo.consumeReset(client, record.id);
      await auditRepo.write(client, { actorUserId: user.id, action: "auth.password_reset", entityType: "user", entityId: user.id, requestId: req.id });
      return true;
    });
    if (!updated) return res.status(401).json({ error: "Email verification expired" });
    return res.json({ ok: true, message: "Password updated. Please login again." });
  }));

  app.get("/api/auth/me", authRequired, (req, res) => res.json({ user: req.auth.user }));
  app.post("/api/auth/logout", authRequired, asyncHandler(async (req, res) => {
    const match = /^Bearer\s+(.+)$/i.exec(req.headers.authorization || "");
    await withTransaction(async (client) => {
      await sessionRepo.deleteByTokenHash(client, sha256(match[1].trim()));
      await auditRepo.write(client, { actorUserId: req.auth.userId, action: "auth.logout", entityType: "user", entityId: req.auth.userId, requestId: req.id });
    });
    return res.status(204).send();
  }));
}

module.exports = { registerAuthRoutes };
