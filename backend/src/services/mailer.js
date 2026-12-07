const nodemailer = require("nodemailer");
const pino = require("pino");

const logger = pino({ level: process.env.LOG_LEVEL || "info" });
const mode = String(process.env.MAIL_MODE || "smtp").trim().toLowerCase();
const user = String(process.env.SMTP_USER || "").trim();
const transport = mode === "smtp" && process.env.SMTP_HOST && user && process.env.SMTP_PASS
  ? nodemailer.createTransport({
      host: process.env.SMTP_HOST,
      port: Number(process.env.SMTP_PORT || 587),
      secure: String(process.env.SMTP_SECURE || "false") === "true",
      auth: { user, pass: process.env.SMTP_PASS },
    })
  : null;
let lastTestOtp;

async function sendPasswordResetOtp(email, code) {
  if (process.env.NODE_ENV === "test" && mode === "log") {
    lastTestOtp = { email, code };
    return "test";
  }
  if (!transport) {
    if (process.env.NODE_ENV === "production") throw new Error("SMTP is not configured");
    logger.warn({ mode }, "password reset email not delivered; configure SMTP");
    return "log";
  }
  await transport.sendMail({
    from: process.env.SMTP_FROM || user,
    to: email,
    subject: "RoyalNest Planner password reset code",
    text: `Your RoyalNest Planner password reset code: ${code}. It expires in 10 minutes.`,
    html: `<p>Your RoyalNest Planner password reset code:</p><strong>${code}</strong><p>It expires in 10 minutes.</p>`,
  });
  return "smtp";
}

function getLastTestOtp(email) {
  if (process.env.NODE_ENV !== "test") throw new Error("Test OTP accessor is disabled outside tests");
  if (!lastTestOtp || lastTestOtp.email !== email) return null;
  const result = lastTestOtp;
  lastTestOtp = undefined;
  return result.code;
}

module.exports = { getLastTestOtp, sendPasswordResetOtp };
