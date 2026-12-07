const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");

process.env.NODE_ENV = "test";
process.env.MAIL_MODE = "log";
process.env.RATE_LIMIT_ENABLED = "false";
process.env.DATABASE_SSL ??= "disable";
process.env.OTP_HASH_SECRET = "test-only-otp-hash-secret";
if (process.env.TEST_DATABASE_URL) {
  process.env.DATABASE_URL = process.env.TEST_DATABASE_URL;
  process.env.MIGRATION_DATABASE_URL = process.env.TEST_DATABASE_URL;
}

const Database = require("better-sqlite3");
const { migrate } = require("../src/db/migrate");
const { getPool, closePool } = require("../src/db/pool");
const { app } = require("../src/server");
const { getLastTestOtp } = require("../src/services/mailer");
const { migrateSqlite } = require("../src/db/migrate-sqlite");

let server;
let baseUrl;

async function request(method, pathname, { body, token, headers = {} } = {}) {
  const requestHeaders = { ...headers };
  if (body !== undefined) requestHeaders["Content-Type"] = "application/json";
  if (token) requestHeaders.Authorization = `Bearer ${token}`;
  const response = await fetch(baseUrl + pathname, {
    method,
    headers: requestHeaders,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  let json = null;
  try { json = text ? JSON.parse(text) : null; } catch {}
  return { status: response.status, json, headers: response.headers };
}

const post = (pathname, body, token) => request("POST", pathname, { body, token });
const get = (pathname, token) => request("GET", pathname, { token });
const put = (pathname, body, token) => request("PUT", pathname, { body, token });
const del = (pathname, token) => request("DELETE", pathname, { token });

async function clearDatabase() {
  const pool = getPool();
  await pool.query("TRUNCATE audit_logs, rate_limit_buckets, sqlite_import_map RESTART IDENTITY");
  await pool.query("TRUNCATE users CASCADE");
}

async function register(email, password = "secret123") {
  return post("/api/auth/register", { name: "Test User", email, password });
}

async function createLayout(token, name = "My Villa", rooms = [{ name: "Living", type: "living" }]) {
  return post("/api/layouts", { name, floors: 2, rooms, structures: [{ type: "door" }] }, token);
}

test.before(async () => {
  assert.ok(process.env.TEST_DATABASE_URL, "TEST_DATABASE_URL must point at a disposable real PostgreSQL database");
  await migrate();
  await clearDatabase();
  server = app.listen(0);
  await new Promise((resolve) => server.once("listening", resolve));
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

test.after(async () => {
  if (server) await new Promise((resolve) => server.close(resolve));
  await closePool();
});

test("health checks PostgreSQL and returns a request id", async () => {
  const result = await get("/health");
  assert.equal(result.status, 200);
  assert.equal(result.json.ok, true);
  assert.equal(result.json.db, "postgres");
  assert.ok(result.headers.get("x-request-id"));
});

test("registration and login return UUID users and bcrypt cost 12", async () => {
  await clearDatabase();
  const created = await register("Alice@Example.com");
  assert.equal(created.status, 201);
  assert.match(created.json.user.id, /^[0-9a-f-]{36}$/i);
  assert.equal(created.json.user.email, "alice@example.com");
  assert.ok(created.json.token);
  const stored = await getPool().query("SELECT password_hash FROM users WHERE id = $1", [created.json.user.id]);
  assert.match(stored.rows[0].password_hash, /^\$2[aby]\$12\$/);
  const login = await post("/api/auth/login", { email: "alice@example.com", password: "secret123" });
  assert.equal(login.status, 200);
  assert.ok(login.json.token);
});

test("duplicate email and short password are rejected", async () => {
  await clearDatabase();
  await register("duplicate@example.com");
  assert.equal((await register("DUPLICATE@example.com")).status, 409);
  assert.equal((await register("short@example.com", "123")).status, 400);
  assert.equal((await post("/api/auth/login", { email: "duplicate@example.com", password: "incorrect" })).status, 401);
});

test("sessions store only SHA-256 token hashes and logout is audited", async () => {
  await clearDatabase();
  const registered = await register("session@example.com");
  const row = await getPool().query("SELECT token_hash FROM sessions WHERE user_id = $1", [registered.json.user.id]);
  assert.equal(row.rows.length, 1);
  assert.equal(row.rows[0].token_hash.trim(), crypto.createHash("sha256").update(registered.json.token).digest("hex"));
  assert.notEqual(row.rows[0].token_hash.trim(), registered.json.token);
  assert.equal((await post("/api/auth/logout", {}, registered.json.token)).status, 204);
  assert.equal((await get("/api/auth/me", registered.json.token)).status, 401);
  const audit = await getPool().query("SELECT action FROM audit_logs ORDER BY created_at");
  assert.deepEqual(audit.rows.map((entry) => entry.action), ["auth.register", "auth.logout"]);
});

test("layout CRUD, JSON validation, soft deletion, versions, and restore work", async () => {
  await clearDatabase();
  const user = await register("layout-owner@example.com");
  const created = await createLayout(user.json.token, "Villa One");
  assert.equal(created.status, 201);
  const layoutId = created.json.id;
  assert.match(layoutId, /^[0-9a-f-]{36}$/i);
  assert.deepEqual(created.json.rooms, [{ name: "Living", type: "living" }]);

  const list = await get("/api/layouts", user.json.token);
  assert.equal(list.json.length, 1);
  assert.equal(list.json[0].roomsCount, 1);
  assert.equal((await get(`/api/layouts/${layoutId}`, user.json.token)).json.name, "Villa One");

  const updated = await put(`/api/layouts/${layoutId}`, {
    name: "Villa Two", floors: 3, rooms: [{ name: "Bedroom" }], structures: [],
  }, user.json.token);
  assert.equal(updated.status, 200);
  assert.equal(updated.json.name, "Villa Two");
  const versions = await get(`/api/layouts/${layoutId}/versions`, user.json.token);
  assert.deepEqual(versions.json.map((version) => version.version), [2, 1]);
  assert.deepEqual(versions.json[1].rooms, [{ name: "Living", type: "living" }]);

  const restored = await post(`/api/layouts/${layoutId}/restore/1`, {}, user.json.token);
  assert.equal(restored.status, 200);
  assert.equal(restored.json.name, "Villa One");
  const afterRestore = await get(`/api/layouts/${layoutId}/versions`, user.json.token);
  assert.deepEqual(afterRestore.json.map((version) => version.version), [3, 2, 1]);

  const invalid = await post("/api/layouts", { name: "bad", floors: -1, rooms: {}, structures: [] }, user.json.token);
  assert.equal(invalid.status, 400);
  assert.equal((await del(`/api/layouts/${layoutId}`, user.json.token)).status, 204);
  assert.equal((await get(`/api/layouts/${layoutId}`, user.json.token)).status, 404);
  assert.deepEqual((await get("/api/layouts", user.json.token)).json, []);
  const actions = await getPool().query("SELECT action FROM audit_logs WHERE entity_id = $1 ORDER BY created_at", [layoutId]);
  assert.deepEqual(actions.rows.map((entry) => entry.action), ["layout.restore", "layout.delete"]);
});

test("user A cannot read, update, or delete user B layouts", async () => {
  await clearDatabase();
  const owner = await register("owner@example.com");
  const other = await register("other@example.com");
  const layout = await createLayout(owner.json.token, "Private");
  const id = layout.json.id;
  assert.equal((await get(`/api/layouts/${id}`, other.json.token)).status, 404);
  assert.equal((await get(`/api/layouts/${id}/versions`, other.json.token)).status, 404);
  assert.equal((await post(`/api/layouts/${id}/restore/1`, {}, other.json.token)).status, 404);
  assert.equal((await put(`/api/layouts/${id}`, { name: "Stolen", floors: 1, rooms: [], structures: [] }, other.json.token)).status, 404);
  assert.equal((await del(`/api/layouts/${id}`, other.json.token)).status, 404);
  assert.equal((await get(`/api/layouts/${id}`, owner.json.token)).status, 200);
  assert.deepEqual((await get("/api/layouts", other.json.token)).json, []);
});

test("projects are owner scoped and foreign project IDs cannot be attached to layouts", async () => {
  await clearDatabase();
  const a = await register("project-a@example.com");
  const b = await register("project-b@example.com");
  const project = await post("/api/projects", { name: "A's project" }, a.json.token);
  assert.equal(project.status, 201);
  assert.equal((await get("/api/projects", b.json.token)).json.length, 0);
  const attempt = await post("/api/layouts", { name: "foreign", floors: 1, rooms: [], structures: [], projectId: project.json.id }, b.json.token);
  assert.equal(attempt.status, 404);
  assert.equal((await del(`/api/projects/${project.json.id}`, b.json.token)).status, 404);
});

test("OTP is hashed, expires in ten minutes, allows five attempts, and is single use", async () => {
  await clearDatabase();
  const registered = await register("otp@example.com");
  const sent = await post("/api/auth/forgot-password/send-otp", { email: "otp@example.com" });
  assert.equal(sent.status, 200);
  assert.equal(sent.json.deliveryMode, "test");
  assert.ok(new Date(sent.json.expiresAt).getTime() - Date.now() <= 600_000);
  const otp = getLastTestOtp("otp@example.com");
  const stored = await getPool().query("SELECT otp_hash FROM password_resets WHERE user_id = $1", [registered.json.user.id]);
  assert.equal(stored.rows[0].otp_hash.trim(), crypto.createHmac("sha256", process.env.OTP_HASH_SECRET).update(otp).digest("hex"));
  assert.notEqual(stored.rows[0].otp_hash.trim(), otp);
  for (let i = 0; i < 4; i++) assert.equal((await post("/api/auth/forgot-password/verify-otp", { email: "otp@example.com", otp: "000000" })).status, 401);
  const verified = await post("/api/auth/forgot-password/verify-otp", { email: "otp@example.com", otp });
  assert.equal(verified.status, 200);
  const resetRow = await getPool().query("SELECT reset_token_hash, otp_hash FROM password_resets WHERE user_id = $1", [registered.json.user.id]);
  assert.equal(resetRow.rows[0].reset_token_hash.trim(), crypto.createHash("sha256").update(verified.json.resetToken).digest("hex"));
  assert.equal(resetRow.rows[0].otp_hash, null);
  assert.equal((await post("/api/auth/forgot-password/verify-otp", { email: "otp@example.com", otp })).status, 401);
  const reset = await post("/api/auth/forgot-password/reset", { email: "otp@example.com", resetToken: verified.json.resetToken, newPassword: "new-secret-123" });
  assert.equal(reset.status, 200);
  assert.equal((await post("/api/auth/forgot-password/reset", { email: "otp@example.com", resetToken: verified.json.resetToken, newPassword: "other-secret-123" })).status, 401);
  assert.equal((await get("/api/auth/me", registered.json.token)).status, 401);
  assert.equal((await post("/api/auth/login", { email: "otp@example.com", password: "new-secret-123" })).status, 200);
  const actions = await getPool().query("SELECT action FROM audit_logs WHERE actor_user_id = $1 ORDER BY created_at", [registered.json.user.id]);
  assert.ok(actions.rows.some((entry) => entry.action === "auth.password_reset"));
});

test("fifth invalid OTP consumes the reset attempt", async () => {
  await clearDatabase();
  await register("attempts@example.com");
  await post("/api/auth/forgot-password/send-otp", { email: "attempts@example.com" });
  const otp = getLastTestOtp("attempts@example.com");
  for (let i = 0; i < 5; i++) assert.equal((await post("/api/auth/forgot-password/verify-otp", { email: "attempts@example.com", otp: "000000" })).status, 401);
  assert.equal((await post("/api/auth/forgot-password/verify-otp", { email: "attempts@example.com", otp })).status, 401);
});

test("expired OTPs cannot be exchanged for reset tokens", async () => {
  await clearDatabase();
  const user = await register("expired@example.com");
  await post("/api/auth/forgot-password/send-otp", { email: "expired@example.com" });
  const otp = getLastTestOtp("expired@example.com");
  await getPool().query("UPDATE password_resets SET expires_at = now() - interval '1 second' WHERE user_id = $1", [user.json.user.id]);
  const result = await post("/api/auth/forgot-password/verify-otp", { email: "expired@example.com", otp });
  assert.equal(result.status, 401);
  assert.equal(result.json.error, "OTP expired");
  const state = await getPool().query("SELECT otp_hash, consumed_at FROM password_resets WHERE user_id = $1", [user.json.user.id]);
  assert.equal(state.rows[0].otp_hash, null);
  assert.ok(state.rows[0].consumed_at);
});

test("legacy SQLite users and layouts import idempotently and PBKDF2 users upgrade on login", async () => {
  await clearDatabase();
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "royalnest-sqlite-import-"));
  const sqlitePath = path.join(dir, "planner.db");
  const sqlite = new Database(sqlitePath);
  sqlite.exec(`
    CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL, password_hash TEXT NOT NULL, salt TEXT NOT NULL, created_at TEXT NOT NULL);
    CREATE TABLE layouts (id INTEGER PRIMARY KEY, user_id INTEGER, name TEXT NOT NULL, floors INTEGER NOT NULL, rooms_json TEXT NOT NULL, structures_json TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
  `);
  const password = "legacy-secret-123";
  const salt = "0123456789abcdef0123456789abcdef";
  const passwordHash = crypto.pbkdf2Sync(password, salt, 100_000, 64, "sha512").toString("hex");
  sqlite.prepare("INSERT INTO users VALUES (?, ?, ?, ?, ?, ?)").run(7, "Old User", "legacy@example.com", passwordHash, salt, "2025-01-01 00:00:00");
  sqlite.prepare("INSERT INTO layouts VALUES (?, ?, ?, ?, ?, ?, ?, ?)").run(21, 7, "Imported Plan", 2, JSON.stringify([{ name: "Kitchen" }]), JSON.stringify([]), "2025-01-02 00:00:00", "2025-01-03 00:00:00");
  sqlite.close();

  try {
    assert.deepEqual(await migrateSqlite(sqlitePath), { usersImported: 1, usersMapped: 0, layoutsImported: 1, layoutsSkipped: 0 });
    assert.deepEqual(await migrateSqlite(sqlitePath), { usersImported: 0, usersMapped: 0, layoutsImported: 0, layoutsSkipped: 0 });
    const login = await post("/api/auth/login", { email: "legacy@example.com", password });
    assert.equal(login.status, 200);
    const user = await getPool().query("SELECT password_algorithm FROM users WHERE email = $1", ["legacy@example.com"]);
    assert.equal(user.rows[0].password_algorithm, "bcrypt");
    const layouts = await get("/api/layouts", login.json.token);
    assert.equal(layouts.json.length, 1);
    const layout = await get(`/api/layouts/${layouts.json[0].id}`, login.json.token);
    assert.equal(layout.json.name, "Imported Plan");
    assert.deepEqual(layout.json.rooms, [{ name: "Kitchen" }]);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test("cleanup endpoint requires the cron secret and removes expired state", async () => {
  await clearDatabase();
  process.env.CRON_SECRET = "test-cron-secret-not-for-production";
  assert.equal((await get("/api/cron/cleanup")).status, 401);
  const result = await request("GET", "/api/cron/cleanup", { headers: { Authorization: `Bearer ${process.env.CRON_SECRET}` } });
  assert.equal(result.status, 200);
  assert.equal(result.json.ok, true);
});

test("AI routes preserve validation and sanitization behavior", async () => {
  delete process.env.GEMINI_API_KEY;
  assert.equal((await post("/api/ai/generate-plan", {})).status, 400);
  assert.equal((await post("/api/ai/edit-plan", {})).status, 400);
  assert.equal((await post("/api/ai/generate-plan", { prompt: "3 BHK house" })).status, 503);
});
