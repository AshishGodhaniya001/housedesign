require("dotenv").config();

const crypto = require("crypto");
const express = require("express");
const cors = require("cors");
const pino = require("pino");
const { getPool, closePool } = require("./db/pool");
const { withTransaction } = require("./db/transaction");
const aiGenerationRepo = require("./repositories/aiGenerationRepo");
const { registerAuthRoutes } = require("./routes/authRoutes");
const { registerLayoutRoutes } = require("./routes/layoutRoutes");
const { registerMaintenanceRoutes } = require("./routes/maintenanceRoutes");
const { limit, optionalAuth, rateLimit } = require("./middleware/security");

const app = express();
const PORT = Number(process.env.PORT || 8000);
const GEMINI_MODEL = String(process.env.GEMINI_MODEL || "gemini-2.5-flash").trim();
const logger = pino({ level: process.env.LOG_LEVEL || "info", redact: ["req.headers.authorization"] });
app.set("trust proxy", Number(process.env.TRUST_PROXY_HOPS || 1));
app.use((req, res, next) => {
  const candidate = String(req.headers["x-request-id"] || "");
  req.id = /^[a-zA-Z0-9._-]{1,100}$/.test(candidate) ? candidate : crypto.randomUUID();
  res.setHeader("x-request-id", req.id);
  const startedAt = Date.now();
  res.on("finish", () => logger.info({ requestId: req.id, method: req.method, path: req.path, statusCode: res.statusCode, durationMs: Date.now() - startedAt }, "request"));
  next();
});
app.use(cors());
app.use(express.json({ limit: "2mb" }));

function getClientIp(req) {
  return req.ip || req.socket?.remoteAddress || "unknown";
}

async function databaseHealth(_req, res, next) {
  try {
    await getPool().query("SELECT 1");
    return res.json({ ok: true, db: "postgres", auth: true, timestamp: new Date().toISOString() });
  } catch (error) {
    return next(error);
  }
}
app.get("/health", databaseHealth);
app.get("/api/health", databaseHealth);
app.get("/", (_req, res) => res.json({
  ok: true,
  service: "royalnest-planner-api",
  docs: ["/health", "/api/auth/register", "/api/auth/login", "/api/auth/forgot-password/send-otp", "/api/auth/forgot-password/verify-otp", "/api/auth/forgot-password/reset", "/api/layouts", "/api/ai/generate-plan", "/api/ai/edit-plan"],
}));

registerAuthRoutes(app);
registerLayoutRoutes(app);
registerMaintenanceRoutes(app);
app.post("/api/generate", (req, res) => res.json({ ok: true, message: "Use /api/layouts endpoints for database persistence.", input: req.body ?? {} }));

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

app.post("/api/ai/generate-plan", optionalAuth, limit(aiRateLimit), async (req, res) => {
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

  const generationId = await withTransaction((client) => aiGenerationRepo.start(client, {
    userId: req.auth?.userId || null, prompt, model: GEMINI_MODEL, requestId: req.id,
  }));
  try {
    const program = await generateAiProgram(prompt);
    await withTransaction((client) => aiGenerationRepo.finish(client, { id: generationId, status: "succeeded", output: program }));
    res.json({ ok: true, program });
  } catch (error) {
    await withTransaction((client) => aiGenerationRepo.finish(client, { id: generationId, status: "failed", errorCode: error?.name || "provider_error" }));
    logger.error({ requestId: req.id, event: "ai_generate_failed" }, "AI plan generation failed");
    res.status(502).json({ error: "AI generation failed. Please try again." });
  }
});

app.post("/api/ai/edit-plan", optionalAuth, limit(aiRateLimit), async (req, res) => {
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

  const generationId = await withTransaction((client) => aiGenerationRepo.start(client, {
    userId: req.auth?.userId || null, prompt, model: GEMINI_MODEL, requestId: req.id,
  }));
  try {
    const currentProgram =
      req.body?.currentProgram && typeof req.body.currentProgram === "object"
        ? req.body.currentProgram
        : {};
    const { program, editSummary } = await editAiProgram(
      prompt,
      currentProgram
    );
    await withTransaction((client) => aiGenerationRepo.finish(client, { id: generationId, status: "succeeded", output: { program, editSummary } }));
    res.json({ ok: true, program, editSummary });
  } catch (error) {
    await withTransaction((client) => aiGenerationRepo.finish(client, { id: generationId, status: "failed", errorCode: error?.name || "provider_error" }));
    logger.error({ requestId: req.id, event: "ai_edit_failed" }, "AI plan edit failed");
    res.status(502).json({ error: "AI edit failed. Please try again." });
  }
});


app.use((req, res) => res.status(404).json({ error: "Not found", requestId: req.id }));
app.use((error, req, res, _next) => {
  logger.error({ requestId: req?.id, code: error?.code, statusCode: error?.statusCode }, "request failed");
  if (res.headersSent) return;
  return res.status(error.statusCode || 500).json({ error: error.statusCode ? error.message : "Internal server error", requestId: req?.id });
});

if (require.main === module) {
  if (!process.env.DATABASE_URL) throw new Error("DATABASE_URL is required for PostgreSQL mode");
  app.listen(PORT, "0.0.0.0", () => logger.info({ port: PORT }, "RoyalNest PostgreSQL API listening"));
}

module.exports = { app, closePool, logger, sanitizeProgram };
