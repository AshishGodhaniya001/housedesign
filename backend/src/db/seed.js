require("dotenv").config();

const bcrypt = require("bcryptjs");
const { getPool, closePool } = require("./pool");
const { withTransaction } = require("./transaction");
const userRepo = require("../repositories/userRepo");

async function seed() {
  if (process.env.NODE_ENV === "production") throw new Error("The development seed is disabled in production");
  const email = String(process.env.SEED_EMAIL || "").trim().toLowerCase();
  const password = String(process.env.SEED_PASSWORD || "");
  const name = String(process.env.SEED_NAME || "Local Planner").trim();
  if (!email || !password || password.trim().length < 12) {
    throw new Error("Set SEED_EMAIL and SEED_PASSWORD (at least 12 characters); this script only creates development users");
  }
  const result = await withTransaction(async (client) => {
    const existing = await userRepo.findByEmail(client, email);
    if (existing) return { created: false, user: existing };
    const user = await userRepo.create(client, { name, email, passwordHash: await bcrypt.hash(password, 12) });
    return { created: true, user };
  });
  process.stdout.write(`${result.created ? "created" : "already exists"} development user ${result.user.email}\n`);
}

if (require.main === module) {
  seed().catch((error) => {
    console.error(`seed failed: ${error.message}`);
    process.exitCode = 1;
  }).finally(closePool);
}

module.exports = { seed };
