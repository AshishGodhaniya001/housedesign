require("dotenv").config();

const crypto = require("crypto");
const express = require("express");
const cors = require("cors");
const nodemailer = require("nodemailer");
const { db, dbPath } = require("./db");

const app = express();
const PORT = Number(process.env.PORT || 8000);
const RATE_LIMIT_ENABLED = String(process.env.RATE_LIMIT_ENABLED ?? "true").trim().toLowerCase() !== "false";
const SESSION_TTL_DAYS = 30;
const PASSWORD_RESET_TTL_MINUTES = 10;
const PASSWORD_RESET_OTP_TTL_MINUTES = 10;
const MAIL_MODE = String(process.env.MAIL_MODE || "log").trim().toLowerCase();
const SMTP_HOST = String(process.env.SMTP_HOST || "").trim();
const SMTP_PORT = Number(process.env.SMTP_PORT || 587);
const SMTP_SECURE = String(process.env.SMTP_SECURE || "false") === "true";
const SMTP_USER = String(process.env.SMTP_USER || "").trim();
const SMTP_PASS = String(process.env.SMTP_PASS || "").trim();
const SMTP_FROM = String(process.env.SMTP_FROM || SMTP_USER).trim();

const GEMINI_MODEL = String(process.env.GEMINI_MODEL || "gemini-flash-latest").trim();

const mailTransport =
  MAIL_MODE === "smtp" && SMTP_HOST && SMTP_USER && SMTP_PASS && SMTP_FROM
    ? nodemailer.createTransport({
        host: SMTP_HOST,
        port: SMTP_PORT,
        secure: SMTP_SECURE,
        auth: {
          user: SMTP_USER,
          pass: SMTP_PASS,
        },
      })
    : null;

app.use(cors());
app.use(express.json({ limit: "2mb" }));

// --- In-memory rate limiter (zero-dependency) ---
const rateLimitStore = new Map();

function rateLimit(options) {
  const {
    windowMs,
    max,
    keyGenerator,
    error,
    code = 429,
    message = "Too many requests. Please try again later.",
  } = options;

  return function rateLimitMiddleware(req, res, next) {
    const key = keyGenerator(req);
    const now = Date.now();
    let entries = rateLimitStore.get(key);

    if (!entries) {
      entries = [];
      rateLimitStore.set(key, entries);
    }

    const cutoff = now - windowMs;
    let i = entries.length;
    while (i--) {
      if (entries[i] <= cutoff) {
        entries.splice(i, 1);
      }
    }

    if (entries.length >= max) {
      return res.status(code).json({
        error: error || message,
        retryAfter: Math.ceil((Math.min(entries[0] + windowMs, now + windowMs) - now) / 1000),
      });
    }

    entries.push(now);
    next();
  };
}

const getClientIp = (req) =>
  req.headers["x-forwarded-for"]?.split(",")[0]?.trim() ||
  req.socket?.remoteAddress ||
  req.ip ||
  "unknown";

const noLimit = (req, res, next) => next();
const limit = (real) => (RATE_LIMIT_ENABLED ? real : noLimit);

const authIpRateLimit = rateLimit({
  windowMs: 60_000,
  max: 5,
  keyGenerator: getClientIp,
  error: "Too many attempts. Please wait a minute and try again.",
});

function emailRateLimit(windowMs, max) {
  return rateLimit({
    windowMs,
    max,
    keyGenerator: (req) =>
      normalizeEmail(req.body?.email || "") + ":" + getClientIp(req),
    error: "Too many requests for this email. Please wait before trying again.",
  });
}

app.get("/", (_, res) => {
  res.json({
    ok: true,
    service: "floor-planner-backend",
    docs: [
      "/health",
      "/api/auth/register",
      "/api/auth/login",
      "/api/auth/forgot-password/send-otp",
      "/api/auth/forgot-password/verify-otp",
"/api/auth/forgot-password/reset",
      "/api/layouts",
      "/api/ai/generate-plan",
      "/api/ai/edit-plan",
    ],
  });
});

function parseList(value, fieldName) {
  if (!Array.isArray(value)) {
    throw new Error(`${fieldName} must be an array`);
  }
  return value;
}

function sanitizeLayoutBody(body) {
  const name =
    typeof body?.name === "string" && body.name.trim().length > 0
      ? body.name.trim()
      : "Untitled Layout";

  const floors = Math.max(1, Number(body?.floors || 1) || 1);
  const rooms = parseList(body?.rooms ?? [], "rooms");
  const structures = parseList(body?.structures ?? [], "structures");

  return { name, floors, rooms, structures };
}

function normalizeEmail(email) {
  if (typeof email !== "string") return "";
  return email.trim().toLowerCase();
}

function hashPassword(password, salt) {
  return crypto
    .pbkdf2Sync(password, salt, 100000, 64, "sha512")
    .toString("hex");
}

function createSession(userId) {
  const token = crypto.randomBytes(48).toString("hex");
  const expiresAt = new Date(
    Date.now() + SESSION_TTL_DAYS * 24 * 60 * 60 * 1000
  ).toISOString();

  db.prepare(
    `
    INSERT INTO sessions (token, user_id, expires_at)
    VALUES (?, ?, ?)
    `
  ).run(token, userId, expiresAt);

  return { token, expiresAt };
}

function createPasswordResetToken(userId) {
  const token = crypto.randomBytes(32).toString("hex");
  const expiresAt = new Date(
    Date.now() + PASSWORD_RESET_TTL_MINUTES * 60 * 1000
  ).toISOString();

  db.prepare("DELETE FROM password_reset_tokens WHERE user_id = ?").run(userId);
  db.prepare(
    `
    INSERT INTO password_reset_tokens (token, user_id, expires_at)
    VALUES (?, ?, ?)
    `
  ).run(token, userId, expiresAt);

  return { token, expiresAt };
}

function createPasswordResetOtp(userId) {
  const code = String(Math.floor(100000 + Math.random() * 900000));
  const expiresAt = new Date(
    Date.now() + PASSWORD_RESET_OTP_TTL_MINUTES * 60 * 1000
  ).toISOString();

  db.prepare("DELETE FROM password_reset_otps WHERE user_id = ?").run(userId);
  db.prepare(
    `
    INSERT INTO password_reset_otps (user_id, code, expires_at)
    VALUES (?, ?, ?)
    `
  ).run(userId, code, expiresAt);

  return { code, expiresAt };
}

function clearExpiredSessions() {
  db.prepare("DELETE FROM sessions WHERE datetime(expires_at) <= datetime('now')").run();
}

function clearExpiredPasswordResetTokens() {
  db.prepare(
    "DELETE FROM password_reset_tokens WHERE datetime(expires_at) <= datetime('now')"
  ).run();
}

function clearExpiredPasswordResetOtps() {
  db.prepare(
    "DELETE FROM password_reset_otps WHERE datetime(expires_at) <= datetime('now')"
  ).run();
}

async function sendPasswordResetOtpEmail(email, code) {
  if (MAIL_MODE === "smtp") {
    if (!mailTransport) {
      throw new Error("SMTP is not configured");
    }

    await mailTransport.sendMail({
      from: SMTP_FROM,
      to: email,
      subject: "RoyalNest Planner password reset code",
      text: `Your RoyalNest Planner password reset code is ${code}. It expires in ${PASSWORD_RESET_OTP_TTL_MINUTES} minutes.`,
      html: `
        <div style="font-family:Arial,sans-serif;line-height:1.5;color:#1f2933">
          <h2 style="margin-bottom:8px;">Password Reset Code</h2>
          <p>Use this code to continue resetting your password:</p>
          <div style="font-size:28px;font-weight:700;letter-spacing:6px;margin:18px 0;color:#17324a;">
            ${code}
          </div>
          <p>This code expires in ${PASSWORD_RESET_OTP_TTL_MINUTES} minutes.</p>
        </div>
      `,
    });
    return "smtp";
  }

  console.log(`[mail:password-reset] email=${email} otp=${code}`);
  return "log";
}

function toLayoutResponse(row) {
  if (!row) return null;
  return {
    id: row.id,
    userId: row.user_id,
    name: row.name,
    floors: row.floors,
    rooms: JSON.parse(row.rooms_json || "[]"),
    structures: JSON.parse(row.structures_json || "[]"),
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

function authRequired(req, res, next) {
  clearExpiredSessions();

  const header = req.headers.authorization || "";
  const match = /^Bearer\s+(.+)$/i.exec(header);
  if (!match) {
    return res.status(401).json({ error: "Missing bearer token" });
  }

  const token = match[1].trim();
  if (!token) {
    return res.status(401).json({ error: "Invalid bearer token" });
  }

  const session = db
    .prepare(
      `
      SELECT s.token, s.user_id, s.expires_at, u.name, u.email
      FROM sessions s
      INNER JOIN users u ON u.id = s.user_id
      WHERE s.token = ?
      `
    )
    .get(token);

  if (!session) {
    return res.status(401).json({ error: "Session not found" });
  }

  if (new Date(session.expires_at).getTime() <= Date.now()) {
    db.prepare("DELETE FROM sessions WHERE token = ?").run(token);
    return res.status(401).json({ error: "Session expired" });
  }

  req.auth = {
    token,
    userId: session.user_id,
    user: {
      id: session.user_id,
      name: session.name,
      email: session.email,
    },
  };
  return next();
}

app.get("/health", (_, res) => {
  res.json({
    ok: true,
    db: dbPath,
    auth: true,
    timestamp: new Date().toISOString(),
  });
});

// Alias so phone clients that probe `/api/health` still succeed.
app.get("/api/health", (_, res) => {
  res.json({
    ok: true,
    db: dbPath,
    auth: true,
    timestamp: new Date().toISOString(),
  });
});

app.post("/api/auth/register", limit(authIpRateLimit), (req, res) => {
  try {
    const name =
      typeof req.body?.name === "string" && req.body.name.trim().length > 0
        ? req.body.name.trim()
        : "Planner User";
    const email = normalizeEmail(req.body?.email);
    const password = String(req.body?.password || "").trim();

    if (!email || !email.includes("@")) {
      return res.status(400).json({ error: "Valid email is required" });
    }
    if (password.length < 6) {
      return res
        .status(400)
        .json({ error: "Password must be at least 6 characters" });
    }

    const existing = db.prepare("SELECT id FROM users WHERE email = ?").get(email);
    if (existing) {
      return res.status(409).json({ error: "Email already registered" });
    }

    const salt = crypto.randomBytes(16).toString("hex");
    const passwordHash = hashPassword(password, salt);

    const result = db
      .prepare(
        `
        INSERT INTO users (name, email, password_hash, salt)
        VALUES (?, ?, ?, ?)
        `
      )
      .run(name, email, passwordHash, salt);

    const userId = Number(result.lastInsertRowid);
    const session = createSession(userId);

    return res.status(201).json({
      token: session.token,
      expiresAt: session.expiresAt,
      user: { id: userId, name, email },
    });
  } catch (error) {
    return res.status(400).json({ error: error.message || "Invalid request" });
  }
});

app.post("/api/auth/login", limit(authIpRateLimit), (req, res) => {
  const email = normalizeEmail(req.body?.email);
  const password = String(req.body?.password || "").trim();

  if (!email || !password) {
    return res.status(400).json({ error: "Email and password are required" });
  }

  const user = db
    .prepare(
      `
      SELECT id, name, email, password_hash, salt
      FROM users
      WHERE email = ?
      `
    )
    .get(email);

  if (!user) {
    return res.status(401).json({ error: "Invalid credentials" });
  }

  const computed = hashPassword(password, user.salt);
  if (computed !== user.password_hash) {
    return res.status(401).json({ error: "Invalid credentials" });
  }

  const session = createSession(user.id);

  return res.json({
    token: session.token,
    expiresAt: session.expiresAt,
    user: {
      id: user.id,
      name: user.name,
      email: user.email,
    },
  });
});

app.post("/api/auth/forgot-password/send-otp", limit(emailRateLimit(600_000, 3)), async (req, res) => {
  clearExpiredPasswordResetOtps();
  clearExpiredPasswordResetTokens();

  const email = normalizeEmail(req.body?.email);

  if (!email || !email.includes("@")) {
    return res.status(400).json({ error: "Valid email is required" });
  }

  const user = db
    .prepare(
      `
      SELECT id, email
      FROM users
      WHERE email = ?
      `
    )
    .get(email);

  if (!user) {
    return res.status(404).json({ error: "Email not found" });
  }

  const otp = createPasswordResetOtp(user.id);

  try {
    const deliveryMode = await sendPasswordResetOtpEmail(user.email, otp.code);

    return res.json({
      ok: true,
      email: user.email,
      expiresAt: otp.expiresAt,
      deliveryMode,
      message:
        deliveryMode === "smtp"
          ? "OTP sent to your email."
          : "OTP generated. Check backend logs in local mode.",
    });
  } catch (error) {
    db.prepare("DELETE FROM password_reset_otps WHERE user_id = ?").run(user.id);
    return res
      .status(500)
      .json({ error: error.message || "Failed to send OTP email" });
  }
});

app.post("/api/auth/forgot-password/verify-otp", limit(emailRateLimit(600_000, 10)), (req, res) => {
  clearExpiredPasswordResetOtps();
  clearExpiredPasswordResetTokens();

  const email = normalizeEmail(req.body?.email);
  const otp = String(req.body?.otp || "").trim();

  if (!email || !email.includes("@")) {
    return res.status(400).json({ error: "Valid email is required" });
  }
  if (!/^\d{6}$/.test(otp)) {
    return res.status(400).json({ error: "Enter a valid 6-digit OTP" });
  }

  const user = db
    .prepare(
      `
      SELECT id, email
      FROM users
      WHERE email = ?
      `
    )
    .get(email);

  if (!user) {
    return res.status(404).json({ error: "Email not found" });
  }

  const otpRecord = db
    .prepare(
      `
      SELECT user_id, code, expires_at
      FROM password_reset_otps
      WHERE user_id = ? AND code = ?
      `
    )
    .get(user.id, otp);

  if (!otpRecord) {
    return res.status(401).json({ error: "Invalid OTP" });
  }

  if (new Date(otpRecord.expires_at).getTime() <= Date.now()) {
    db.prepare("DELETE FROM password_reset_otps WHERE user_id = ?").run(user.id);
    return res.status(401).json({ error: "OTP expired" });
  }

  const reset = createPasswordResetToken(user.id);
  db.prepare("DELETE FROM password_reset_otps WHERE user_id = ?").run(user.id);

  return res.json({
    ok: true,
    email: user.email,
    resetToken: reset.token,
    expiresAt: reset.expiresAt,
    message: "Email verified. You can now set a new password.",
  });
});

app.post("/api/auth/forgot-password/reset", limit(emailRateLimit(600_000, 5)), (req, res) => {
  clearExpiredPasswordResetTokens();

  const email = normalizeEmail(req.body?.email);
  const resetToken = String(req.body?.resetToken || "").trim();
  const newPassword = String(req.body?.newPassword || "").trim();

  if (!email || !email.includes("@")) {
    return res.status(400).json({ error: "Valid email is required" });
  }
  if (!resetToken) {
    return res.status(400).json({ error: "Verification is required first" });
  }
  if (newPassword.length < 6) {
    return res
      .status(400)
      .json({ error: "New password must be at least 6 characters" });
  }

  const user = db
    .prepare(
      `
      SELECT id
      FROM users
      WHERE email = ?
      `
    )
    .get(email);

  if (!user) {
    return res.status(404).json({ error: "Email not found" });
  }

  const resetRecord = db
    .prepare(
      `
      SELECT token, user_id, expires_at
      FROM password_reset_tokens
      WHERE token = ? AND user_id = ?
      `
    )
    .get(resetToken, user.id);

  if (!resetRecord) {
    return res.status(401).json({ error: "Email verification expired" });
  }

  if (new Date(resetRecord.expires_at).getTime() <= Date.now()) {
    db.prepare("DELETE FROM password_reset_tokens WHERE token = ?").run(resetToken);
    return res.status(401).json({ error: "Email verification expired" });
  }

  const salt = crypto.randomBytes(16).toString("hex");
  const passwordHash = hashPassword(newPassword, salt);

  db.prepare(
    `
    UPDATE users
    SET password_hash = ?, salt = ?
    WHERE id = ?
    `
  ).run(passwordHash, salt, user.id);

  db.prepare("DELETE FROM sessions WHERE user_id = ?").run(user.id);
  db.prepare("DELETE FROM password_reset_tokens WHERE user_id = ?").run(user.id);

  return res.json({
    ok: true,
    message: "Password updated. Please login again.",
  });
});

app.get("/api/auth/me", authRequired, (req, res) => {
  return res.json({
    user: req.auth.user,
  });
});

app.post("/api/auth/logout", authRequired, (req, res) => {
  db.prepare("DELETE FROM sessions WHERE token = ?").run(req.auth.token);
  return res.status(204).send();
});

app.get("/api/layouts", authRequired, (req, res) => {
  const rows = db
    .prepare(
      `
      SELECT id, user_id, name, floors, rooms_json, structures_json, created_at, updated_at
      FROM layouts
      WHERE user_id = ?
      ORDER BY datetime(updated_at) DESC, id DESC
      `
    )
    .all(req.auth.userId);

  res.json(
    rows.map((row) => {
      const layout = toLayoutResponse(row);
      return {
        id: layout.id,
        userId: layout.userId,
        name: layout.name,
        floors: layout.floors,
        roomsCount: layout.rooms.length,
        structuresCount: layout.structures.length,
        createdAt: layout.createdAt,
        updatedAt: layout.updatedAt,
      };
    })
  );
});

app.get("/api/layouts/:id", authRequired, (req, res) => {
  const id = Number(req.params.id);
  if (!Number.isInteger(id) || id <= 0) {
    return res.status(400).json({ error: "Invalid layout id" });
  }

  const row = db
    .prepare(
      `
      SELECT id, user_id, name, floors, rooms_json, structures_json, created_at, updated_at
      FROM layouts
      WHERE id = ? AND user_id = ?
      `
    )
    .get(id, req.auth.userId);

  if (!row) {
    return res.status(404).json({ error: "Layout not found" });
  }

  return res.json(toLayoutResponse(row));
});

app.post("/api/layouts", authRequired, (req, res) => {
  try {
    const payload = sanitizeLayoutBody(req.body);
    const now = new Date().toISOString();
    const result = db
      .prepare(
        `
        INSERT INTO layouts (user_id, name, floors, rooms_json, structures_json, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        `
      )
      .run(
        req.auth.userId,
        payload.name,
        payload.floors,
        JSON.stringify(payload.rooms),
        JSON.stringify(payload.structures),
        now,
        now
      );

    const row = db
      .prepare(
        `
        SELECT id, user_id, name, floors, rooms_json, structures_json, created_at, updated_at
        FROM layouts
        WHERE id = ? AND user_id = ?
        `
      )
      .get(result.lastInsertRowid, req.auth.userId);

    res.status(201).json(toLayoutResponse(row));
  } catch (error) {
    res.status(400).json({ error: error.message || "Invalid payload" });
  }
});

app.put("/api/layouts/:id", authRequired, (req, res) => {
  const id = Number(req.params.id);
  if (!Number.isInteger(id) || id <= 0) {
    return res.status(400).json({ error: "Invalid layout id" });
  }

  const existing = db
    .prepare("SELECT id FROM layouts WHERE id = ? AND user_id = ?")
    .get(id, req.auth.userId);
  if (!existing) {
    return res.status(404).json({ error: "Layout not found" });
  }

  try {
    const payload = sanitizeLayoutBody(req.body);
    const now = new Date().toISOString();

    db.prepare(
      `
      UPDATE layouts
      SET name = ?, floors = ?, rooms_json = ?, structures_json = ?, updated_at = ?
      WHERE id = ? AND user_id = ?
      `
    ).run(
      payload.name,
      payload.floors,
      JSON.stringify(payload.rooms),
      JSON.stringify(payload.structures),
      now,
      id,
      req.auth.userId
    );

    const row = db
      .prepare(
        `
        SELECT id, user_id, name, floors, rooms_json, structures_json, created_at, updated_at
        FROM layouts
        WHERE id = ? AND user_id = ?
        `
      )
      .get(id, req.auth.userId);

    res.json(toLayoutResponse(row));
  } catch (error) {
    res.status(400).json({ error: error.message || "Invalid payload" });
  }
});

app.delete("/api/layouts/:id", authRequired, (req, res) => {
  const id = Number(req.params.id);
  if (!Number.isInteger(id) || id <= 0) {
    return res.status(400).json({ error: "Invalid layout id" });
  }

  const result = db
    .prepare("DELETE FROM layouts WHERE id = ? AND user_id = ?")
    .run(id, req.auth.userId);
  if (result.changes === 0) {
    return res.status(404).json({ error: "Layout not found" });
  }

  return res.status(204).send();
});

// Compatibility endpoint for existing generate API calls.
app.post("/api/generate", (req, res) => {
  res.json({
    ok: true,
    message: "Use /api/layouts endpoints for database persistence.",
    input: req.body ?? {},
  });
});

const ROOM_TYPE_KEYS = [
  "bedroom",
  "kitchen",
  "bathroom",
  "living",
  "dining",
  "guestRoom",
  "studyRoom",
  "poojaRoom",
  "balcony",
  "utility",
  "storeRoom",
  "garage",
  "office",
  "kidsRoom",
  "stairs",
  "servantRoom",
];

function clampInt(value, min, max, fallback) {
  const n = Number(value);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, Math.round(n)));
}

function extractJson(text) {
  const cleaned = String(text).trim();
  if (!cleaned) return {};

  const fenced = cleaned.match(/```(?:json)?\s*([\s\S]*?)```/i);
  const candidate = fenced ? fenced[1].trim() : cleaned;

  for (const startChar of ["{", "["]) {
    const start = candidate.indexOf(startChar);
    if (start < 0) continue;
    let depth = 0;
    let inString = false;
    let escaped = false;
    for (let i = start; i < candidate.length; i++) {
      const ch = candidate[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch === "\\") {
          escaped = true;
        } else if (ch === '"') {
          inString = false;
        }
        continue;
      }
      if (ch === '"') {
        inString = true;
      } else if (ch === startChar) {
        depth++;
      } else if (ch === (startChar === "{" ? "}" : "]")) {
        depth--;
        if (depth === 0) {
          const slice = candidate.slice(start, i + 1);
          try {
            return JSON.parse(slice);
          } catch {
            break;
          }
        }
      }
    }
  }

  try {
    return JSON.parse(candidate);
  } catch {
    return {};
  }
}

function normalizeSide(value, fallback = "north") {
  const side = String(value || "")
    .trim()
    .toLowerCase();
  return ["north", "east", "south", "west"].includes(side) ? side : fallback;
}

function sanitizeProgram(raw) {
  const program = {
    floors: clampInt(raw?.floors, 1, 5, 2),
    plotWidthFeet: clampInt(raw?.plotWidthFeet, 28, 100, 40),
    plotDepthFeet: clampInt(raw?.plotDepthFeet, 40, 200, 75),
    roadSide: normalizeSide(raw?.roadSide),
    entranceSide: normalizeSide(raw?.entranceSide),
    vastuEnabled: raw?.vastuEnabled !== false,
    includeCorridors: raw?.includeCorridors !== false,
    parkingSpots: clampInt(raw?.parkingSpots, 0, 8, 0),
    summary:
      typeof raw?.summary === "string" ? raw.summary.slice(0, 500) : "",
    name: typeof raw?.name === "string" ? raw.name.slice(0, 40) : "AI Design",
    plotCoveragePct: Number(raw?.plotCoveragePct) || null,
    totalCarpetSqFt: Number(raw?.totalCarpetSqFt) || null,
  };

  const counts = {};
  const rawCounts =
    raw?.counts && typeof raw.counts === "object" ? raw.counts : {};
  for (const key of ROOM_TYPE_KEYS) {
    counts[key] = clampInt(rawCounts[key], 0, 30, 0);
  }
  if (counts.living === 0) counts.living = 1;
  if (counts.kitchen === 0) counts.kitchen = 1;
  if (counts.bathroom === 0) counts.bathroom = 1;
  if (program.floors > 1 && counts.stairs === 0) counts.stairs = 1;
  // Enforce max total rooms
  const totalRooms = Object.values(counts).reduce((a, b) => a + b, 0);
  if (totalRooms > 50) {
    const excess = totalRooms - 50;
    // Reduce counts proportionally (exclude living/kitchen/bathroom minimums)
    const reducible = Object.keys(counts).filter(
      (k) => k !== "living" && k !== "kitchen" && k !== "bathroom" && counts[k] > 0,
    );
    for (const key of reducible) {
      if (excess <= 0) break;
      const reduceBy = Math.min(counts[key], Math.ceil(excess * (counts[key] / totalRooms)));
      counts[key] -= reduceBy;
      excess -= reduceBy;
    }
  }
  program.counts = counts;

  // Structures (optional)
  if (raw?.structures && Array.isArray(raw.structures)) {
    program.structures = raw.structures.map(
      (s) => ({
        type: s.type && ["door", "window", "pillar", "staircase", "balconyWall"].includes(s.type)
          ? s.type
          : "pillar",
        position: s.position
          ? {
              x: Number(s.position.x) || 0,
              y: Number(s.position.y) || 0,
              width: Number(s.position.width) || 8,
              height: Number(s.position.height) || 8,
            }
          : { x: 0, y: 0, width: 8, height: 8 },
      }),
    );
  } else {
    program.structures = [];
  }

  return program;
}

const AI_SYSTEM_PROMPT = `You are an expert residential architect. Convert a user's natural-language house request into a compact JSON program for a floor-plan app. Respond with ONLY valid JSON, no markdown.

Rules:
- floors: 1 to 5.
- plotWidthFeet: 28 to 100, plotDepthFeet: 40 to 200.
- roadSide and entranceSide: one of "north","east","south","west".
- vastuEnabled: true/false for Vastu-compliant zoning. When true, orient main entrance to north/east, master bedroom to southwest, kitchen to southeast.
- includeCorridors: true/false. When true, ensure minimum 3ft corridors between rooms.
- parkingSpots: 0 to 8. Provide 1 spot per 40 plot sq.ft, rounded up.
- counts: an object where keys are from this exact list and values are whole numbers 0 to 30: bedroom, kitchen, bathroom, living, dining, guestRoom, studyRoom, poojaRoom, balcony, utility, storeRoom, garage, office, kidsRoom, stairs, servantRoom. Always include at least 1 living room, 1 kitchen, and at least 1 bathroom. If the request says "BHK", add 2 bathrooms when 3 or more bedrooms. Maximum total rooms (sum of all counts) should not exceed 50.
- plotCoveragePct: 15 to 40. Calculate as (total room areas / plot area) * 100, rounded to nearest 5. Adjust room sizes to fit.
- totalCarpetSqFt: approximate total carpet area in sq.ft, calculated from room counts and average sizes: bedroom 120, kitchen 100, bathroom 80, living 200, dining 150, guestRoom 100, poojaRoom 60, balcony 50, utility 80, storeRoom 70, garage 300, office 120, kidsRoom 90, stairs 60, servantRoom 70.
- summary: 1-2 sentences describing the chosen style, Vastu compliance, and plot optimization.
- name: short catchy project name max 40 chars.
- structures: optional array of additional elements. Each structure: type from ["door","window","pillar","staircase","balconyWall"] and position: {x, y, width, height} in canvas pixels (1 foot = 8 pixels).`
async function generateAiProgram(prompt) {
  const apiKey = String(process.env.GEMINI_API_KEY || "").trim();
  if (!apiKey) {
    throw new Error("GEMINI_API_KEY is not set");
  }
  const controller = new AbortController();
  // Gemini free-tier / cold starts can take 20–40s; keep headroom under the
  // Flutter client's 60s timeout.
  const timeout = setTimeout(() => controller.abort(), 45000);
  try {
    const url = `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent?key=${encodeURIComponent(apiKey)}`;
    const response = await fetch(url, {
      method: "POST",
      signal: controller.signal,
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [{ role: "user", parts: [{ text: prompt }] }],
        systemInstruction: { parts: [{ text: AI_SYSTEM_PROMPT }] },
        generationConfig: {
          temperature: 0.4,
          maxOutputTokens: 2000,
          responseMimeType: "application/json",
        },
      }),
    });

    const data = await response.json();
    if (!response.ok) {
      const message =
        data?.error?.message || `Gemini request failed (${response.status})`;
      throw new Error(message);
    }
    const raw =
      data?.candidates?.[0]?.content?.parts?.[0]?.text || "{}";
    if (data?.promptFeedback?.blockReason) {
      throw new Error("Request was blocked by the model safety filter.");
    }
    if (!raw || raw.trim() === "{}") {
      throw new Error("Gemini returned an empty plan. Try again with a clearer prompt.");
    }
    const parsed = extractJson(raw);
    return sanitizeProgram(parsed);
  } catch (error) {
    if (error?.name === "AbortError") {
      throw new Error(
        "Gemini timed out after 45s. Check your network or try again."
      );
    }
    throw error;
  } finally {
    clearTimeout(timeout);
  }
}

const aiRateLimit = rateLimit({
  windowMs: 60_000,
  max: 6,
  keyGenerator: getClientIp,
  error: "Too many AI generations. Please wait a minute.",
});

function requireGeminiConfigured(res) {
  if (!String(process.env.GEMINI_API_KEY || "").trim()) {
    res.status(503).json({
      error:
        "AI is not configured on this server. Set GEMINI_API_KEY in backend/.env to enable AI design.",
    });
    return false;
  }
  return true;
}

const AI_EDIT_SYSTEM_PROMPT = `You are an expert residential architect editing an existing house program for a floor-plan app.
You receive the CURRENT program JSON and a user edit instruction.
Respond with ONLY valid JSON, no markdown.

Output schema (same as generate):
{
  "floors": 1-15,
  "plotWidthFeet": 28-80,
  "plotDepthFeet": 40-120,
  "roadSide": "north"|"east"|"south"|"west",
  "entranceSide": "north"|"east"|"south"|"west",
  "vastuEnabled": true/false,
  "includeCorridors": true/false,
  "parkingSpots": 0-8,
  "counts": { bedroom, kitchen, bathroom, living, dining, guestRoom, studyRoom, poojaRoom, balcony, utility, storeRoom, garage, office, kidsRoom, stairs },
  "summary": "1-2 sentences",
  "name": "short project name",
  "editSummary": "one short sentence describing what you changed"
}

Rules:
- Start from the current program. Only change fields needed for the instruction.
- Keep unrelated counts/settings the same unless the user asks otherwise.
- Always keep at least 1 living, 1 kitchen, and 1 bathroom.
- If the user says "BHK" or bedroom count, update bathroom count sensibly (2+ baths for 3+ bedrooms).
- roadSide/entranceSide must be lowercase.
- If the instruction is unclear, make the smallest reasonable change and explain in editSummary.
- counts keys must be exactly from the list above; values 0-20 integers.`;

async function editAiProgram(prompt, currentProgram) {
  const apiKey = String(process.env.GEMINI_API_KEY || "").trim();
  if (!apiKey) {
    throw new Error("GEMINI_API_KEY is not set");
  }

  const baseline = sanitizeProgram(currentProgram);
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 45000);
  try {
    const url = `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent?key=${encodeURIComponent(apiKey)}`;
    const userPayload = JSON.stringify({
      instruction: prompt,
      currentProgram: baseline,
    });
    const response = await fetch(url, {
      method: "POST",
      signal: controller.signal,
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [
          {
            role: "user",
            parts: [
              {
                text:
                  "Edit this house program according to the instruction.\n" +
                  userPayload,
              },
            ],
          },
        ],
        systemInstruction: { parts: [{ text: AI_EDIT_SYSTEM_PROMPT }] },
        generationConfig: {
          temperature: 0.35,
          maxOutputTokens: 2000,
          responseMimeType: "application/json",
        },
      }),
    });

    const data = await response.json();
    if (!response.ok) {
      const message =
        data?.error?.message || `Gemini request failed (${response.status})`;
      throw new Error(message);
    }
    const raw = data?.candidates?.[0]?.content?.parts?.[0]?.text || "{}";
    if (data?.promptFeedback?.blockReason) {
      throw new Error("Request was blocked by the model safety filter.");
    }
    if (!raw || raw.trim() === "{}") {
      throw new Error(
        "Gemini returned an empty edit. Try a clearer instruction."
      );
    }
    const parsed = extractJson(raw);
    const program = sanitizeProgram(parsed);
    const editSummary =
      typeof parsed?.editSummary === "string" && parsed.editSummary.trim()
        ? parsed.editSummary.trim().slice(0, 240)
        : typeof program.summary === "string" && program.summary
          ? program.summary
          : "Updated the plan from your instruction.";
    return { program, editSummary };
  } catch (error) {
    if (error?.name === "AbortError") {
      throw new Error(
        "Gemini timed out after 45s. Check your network or try again."
      );
    }
    throw error;
  } finally {
    clearTimeout(timeout);
  }
}

app.post("/api/ai/generate-plan", limit(aiRateLimit), async (req, res) => {
  const prompt =
    typeof req.body?.prompt === "string" ? req.body.prompt.trim() : "";
  if (!prompt) {
    return res.status(400).json({ error: "A text prompt is required." });
  }
  if (prompt.length > 2000) {
    return res
      .status(400)
      .json({ error: "Prompt is too long (max 2000 characters)." });
  }
  if (!requireGeminiConfigured(res)) return;

  try {
    const program = await generateAiProgram(prompt);
    res.json({ ok: true, program });
  } catch (error) {
    console.error("[ai/generate-plan]", error.message);
    res.status(502).json({ error: `AI generation failed: ${error.message}` });
  }
});

app.post("/api/ai/edit-plan", limit(aiRateLimit), async (req, res) => {
  const prompt =
    typeof req.body?.prompt === "string" ? req.body.prompt.trim() : "";
  if (!prompt) {
    return res.status(400).json({ error: "An edit instruction is required." });
  }
  if (prompt.length > 2000) {
    return res
      .status(400)
      .json({ error: "Instruction is too long (max 2000 characters)." });
  }
  if (!requireGeminiConfigured(res)) return;

  try {
    const currentProgram =
      req.body?.currentProgram && typeof req.body.currentProgram === "object"
        ? req.body.currentProgram
        : {};
    const { program, editSummary } = await editAiProgram(
      prompt,
      currentProgram
    );
    res.json({ ok: true, program, editSummary });
  } catch (error) {
    console.error("[ai/edit-plan]", error.message);
    res.status(502).json({ error: `AI edit failed: ${error.message}` });
  }
});

app.use((error, _, res, __) => {
  console.error(error);
  res.status(500).json({ error: "Internal server error" });
});

if (require.main === module) {
  const os = require("os");

  function lanIPv4Addresses() {
    const out = [];
    const nets = os.networkInterfaces();
    for (const entries of Object.values(nets)) {
      if (!entries) continue;
      for (const entry of entries) {
        if (entry.family === "IPv4" && !entry.internal) {
          out.push(entry.address);
        }
      }
    }
    return out;
  }

  app.listen(PORT, "0.0.0.0", () => {
    const lan = lanIPv4Addresses();
    console.log(`Backend API listening on http://0.0.0.0:${PORT}`);
    console.log(`Local:   http://localhost:${PORT}`);
    if (lan.length === 0) {
      console.log(
        "LAN:     (no IPv4 found) — connect phone & PC to the same Wi‑Fi"
      );
    } else {
      for (const ip of lan) {
        console.log(`Phone:   http://${ip}:${PORT}/api`);
      }
      console.log(
        "Tip: In the app → Server settings, paste one Phone URL above (or just the IP)."
      );
    }
  });
}

module.exports = { app, db, dbPath, sanitizeProgram };
