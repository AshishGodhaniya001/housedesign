const fs = require("fs");
const os = require("os");
const path = require("path");
const test = require("node:test");
const assert = require("node:assert");

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "royalnest-test-"));
process.env.DB_PATH = path.join(tmpDir, "test.db");
process.env.DB_NAME = "test.db";
process.env.RATE_LIMIT_ENABLED = "false";
process.env.MAIL_MODE = "log";

const { app, db, sanitizeProgram } = require("../src/server");

const server = app.listen(0);
let baseUrl;
let serverReady = false;
server.on("listening", () => {
  serverReady = true;
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

function waitForServer() {
  return new Promise((resolve) => {
    if (serverReady) return resolve();
    server.once("listening", resolve);
  });
}

async function resetDb() {
  await waitForServer();
  db.exec(`
    DELETE FROM password_reset_otps;
    DELETE FROM password_reset_tokens;
    DELETE FROM sessions;
    DELETE FROM layouts;
    DELETE FROM users;
  `);
}

async function post(pathname, body, token) {
  const headers = { "Content-Type": "application/json" };
  if (token) headers["Authorization"] = `Bearer ${token}`;
  const res = await fetch(baseUrl + pathname, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {}
  return { status: res.status, json };
}

async function get(pathname, token) {
  const headers = {};
  if (token) headers["Authorization"] = `Bearer ${token}`;
  const res = await fetch(baseUrl + pathname, { headers });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {}
  return { status: res.status, json };
}

async function register(email, password = "secret123") {
  return post("/api/auth/register", { name: "Test User", email, password });
}

test.before(async () => {
  await waitForServer();
});

test.after(() => {
  server.close();
  try {
    db.close();
  } catch {}
  fs.rmSync(tmpDir, { recursive: true, force: true });
});

test("health endpoint reports ok", async () => {
  const res = await get("/health");
  assert.strictEqual(res.status, 200);
  assert.strictEqual(res.json.ok, true);
  assert.strictEqual(res.json.auth, true);
});

test("register creates a user and returns a token", async () => {
  await resetDb();
  const res = await post("/api/auth/register", {
    name: "Alice",
    email: "alice@example.com",
    password: "secret123",
  });
  assert.strictEqual(res.status, 201);
  assert.ok(res.json.token);
  assert.strictEqual(res.json.user.email, "alice@example.com");
});

test("register rejects duplicate email with 409", async () => {
  await resetDb();
  await post("/api/auth/register", {
    email: "dup@example.com",
    password: "secret123",
  });
  const res = await post("/api/auth/register", {
    email: "dup@example.com",
    password: "secret123",
  });
  assert.strictEqual(res.status, 409);
});

test("register rejects short password with 400", async () => {
  await resetDb();
  const res = await post("/api/auth/register", {
    email: "short@example.com",
    password: "12",
  });
  assert.strictEqual(res.status, 400);
});

test("login succeeds with correct credentials", async () => {
  await resetDb();
  await post("/api/auth/register", {
    name: "Bob",
    email: "bob@example.com",
    password: "secret123",
  });
  const res = await post("/api/auth/login", {
    email: "bob@example.com",
    password: "secret123",
  });
  assert.strictEqual(res.status, 200);
  assert.ok(res.json.token);
});

test("login rejects wrong password with 401", async () => {
  await resetDb();
  await post("/api/auth/register", {
    email: "bob@example.com",
    password: "secret123",
  });
  const res = await post("/api/auth/login", {
    email: "bob@example.com",
    password: "wrongpass",
  });
  assert.strictEqual(res.status, 401);
});

test("GET /api/layouts requires auth", async () => {
  await resetDb();
  const res = await get("/api/layouts");
  assert.strictEqual(res.status, 401);
});

test("layout CRUD lifecycle works for an authenticated user", async () => {
  await resetDb();
  const reg = await post("/api/auth/register", {
    name: "Carol",
    email: "carol@example.com",
    password: "secret123",
  });
  const token = reg.json.token;

  const create = await post(
    "/api/layouts",
    {
      name: "My Villa",
      floors: 2,
      rooms: [{ name: "Living", type: "living", x: 0, y: 0, width: 10, height: 8, floor: 0 }],
      structures: [{ type: "door", x: 20, y: 20, width: 12, height: 4, floor: 0 }],
    },
    token
  );
  assert.strictEqual(create.status, 201);
  const id = create.json.id;

  const list = await get("/api/layouts", token);
  assert.strictEqual(list.status, 200);
  assert.strictEqual(list.json.length, 1);
  assert.strictEqual(list.json[0].roomsCount, 1);

  const one = await get(`/api/layouts/${id}`, token);
  assert.strictEqual(one.status, 200);
  assert.strictEqual(one.json.name, "My Villa");

  const put = await fetch(baseUrl + `/api/layouts/${id}`, {
    method: "PUT",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
    body: JSON.stringify({ name: "Villa 2", floors: 2, rooms: [], structures: [] }),
  });
  assert.strictEqual(put.status, 200);

  const del = await fetch(baseUrl + `/api/layouts/${id}`, {
    method: "DELETE",
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.strictEqual(del.status, 204);

  const missing = await get(`/api/layouts/${id}`, token);
  assert.strictEqual(missing.status, 404);
});

test("layout is scoped to its owner", async () => {
  await resetDb();
  const a = await post("/api/auth/register", {
    email: "owner@example.com",
    password: "secret123",
  });
  const b = await post("/api/auth/register", {
    email: "intruder@example.com",
    password: "secret123",
  });

  const create = await post(
    "/api/layouts",
    { name: "Private", floors: 1, rooms: [], structures: [] },
    a.json.token
  );
  const id = create.json.id;

  const intruder = await get(`/api/layouts/${id}`, b.json.token);
  assert.strictEqual(intruder.status, 404);
});

test("forgot-password OTP flow resets the password", async () => {
  await resetDb();
  const reg = await post("/api/auth/register", {
    name: "Dan",
    email: "dan@example.com",
    password: "oldpass12",
  });
  const userId = reg.json.user.id;

  const send = await post("/api/auth/forgot-password/send-otp", {
    email: "dan@example.com",
  });
  assert.strictEqual(send.status, 200);
  assert.strictEqual(send.json.deliveryMode, "log");

  const otpRecord = db
    .prepare("SELECT code FROM password_reset_otps WHERE user_id = ?")
    .get(userId);
  const otp = otpRecord.code;

  const verify = await post("/api/auth/forgot-password/verify-otp", {
    email: "dan@example.com",
    otp,
  });
  assert.strictEqual(verify.status, 200);
  assert.ok(verify.json.resetToken);

  const reset = await post("/api/auth/forgot-password/reset", {
    email: "dan@example.com",
    resetToken: verify.json.resetToken,
    newPassword: "newpass123",
  });
  assert.strictEqual(reset.status, 200);
  assert.strictEqual(reset.json.ok, true);

  const login = await post("/api/auth/login", {
    email: "dan@example.com",
    password: "newpass123",
  });
  assert.strictEqual(login.status, 200);
  assert.ok(login.json.token);
});

test("verify-otp rejects an invalid code with 401", async () => {
  await resetDb();
  await post("/api/auth/register", {
    email: "eve@example.com",
    password: "secret123",
  });
  const res = await post("/api/auth/forgot-password/verify-otp", {
    email: "eve@example.com",
    otp: "000000",
  });
  assert.strictEqual(res.status, 401);
});

test("AI generate-plan requires a prompt", async () => {
  const res = await post("/api/ai/generate-plan", {});
  assert.strictEqual(res.status, 400);
  assert.ok(res.json.error);
});

test("AI edit-plan requires an instruction", async () => {
  const res = await post("/api/ai/edit-plan", {});
  assert.strictEqual(res.status, 400);
  assert.ok(res.json.error);
});

test("AI generate-plan reports when Gemini is not configured", async () => {
  delete process.env.GEMINI_API_KEY;
  const res = await post("/api/ai/generate-plan", { prompt: "3 BHK house" });
  assert.strictEqual(res.status, 503);
  assert.ok(res.json.error);
});

test("AI program sanitizer adds stairs for multi-floor plans", () => {
  const program = sanitizeProgram({
    floors: 3,
    counts: {
      bedroom: 3,
      kitchen: 1,
      bathroom: 2,
      living: 1,
      stairs: 0,
    },
  });

  assert.strictEqual(program.floors, 3);
  assert.strictEqual(program.counts.stairs, 1);
});
