const layoutRepo = require("../repositories/layoutRepo");
const projectRepo = require("../repositories/projectRepo");
const { getPool } = require("../db/pool");
const { withTransaction } = require("../db/transaction");
const auditRepo = require("../repositories/auditRepo");
const { validateLayoutRequest } = require("../validation/layoutSchema");
const { asyncHandler, authRequired } = require("../middleware/security");
const { z } = require("zod");

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function registerLayoutRoutes(app) {
  app.get("/api/layouts", authRequired, asyncHandler(async (req, res) => {
    return res.json(await layoutRepo.listByOwner(req.auth.userId));
  }));

  app.get("/api/layouts/:id", authRequired, asyncHandler(async (req, res) => {
    if (!uuidPattern.test(req.params.id)) return res.status(400).json({ error: "Invalid layout id" });
    const layout = await layoutRepo.findByOwner(req.params.id, req.auth.userId);
    if (!layout) return res.status(404).json({ error: "Layout not found" });
    return res.json(layout);
  }));

  app.post("/api/layouts", authRequired, asyncHandler(async (req, res) => {
    const payload = validateLayoutRequest(req.body);
    const layout = await layoutRepo.create({ ...payload, userId: req.auth.userId });
    return res.status(201).json(layout);
  }));

  app.put("/api/layouts/:id", authRequired, asyncHandler(async (req, res) => {
    if (!uuidPattern.test(req.params.id)) return res.status(400).json({ error: "Invalid layout id" });
    const payload = validateLayoutRequest(req.body);
    const layout = await layoutRepo.update({ ...payload, id: req.params.id, userId: req.auth.userId });
    if (!layout) return res.status(404).json({ error: "Layout not found" });
    return res.json(layout);
  }));

  app.delete("/api/layouts/:id", authRequired, asyncHandler(async (req, res) => {
    if (!uuidPattern.test(req.params.id)) return res.status(400).json({ error: "Invalid layout id" });
    const deleted = await layoutRepo.softDelete({ id: req.params.id, userId: req.auth.userId, requestId: req.id });
    if (!deleted) return res.status(404).json({ error: "Layout not found" });
    return res.status(204).send();
  }));

  app.get("/api/layouts/:id/versions", authRequired, asyncHandler(async (req, res) => {
    if (!uuidPattern.test(req.params.id)) return res.status(400).json({ error: "Invalid layout id" });
    const versions = await layoutRepo.listVersions({ id: req.params.id, userId: req.auth.userId });
    if (!versions.length && !await layoutRepo.findByOwner(req.params.id, req.auth.userId)) return res.status(404).json({ error: "Layout not found" });
    return res.json(versions);
  }));

  app.post("/api/layouts/:id/restore/:version", authRequired, asyncHandler(async (req, res) => {
    if (!uuidPattern.test(req.params.id)) return res.status(400).json({ error: "Invalid layout id" });
    const version = Number(req.params.version);
    if (!Number.isSafeInteger(version) || version < 1) return res.status(400).json({ error: "Invalid layout version" });
    const layout = await layoutRepo.restore({ id: req.params.id, version, userId: req.auth.userId, requestId: req.id });
    if (!layout) return res.status(404).json({ error: "Layout or version not found" });
    return res.json(layout);
  }));

  app.get("/api/projects", authRequired, asyncHandler(async (req, res) => {
    return res.json(await projectRepo.listByOwner(getPool(), req.auth.userId));
  }));

  app.post("/api/projects", authRequired, asyncHandler(async (req, res) => {
    const parsed = z.object({ name: z.string().trim().min(1).max(160) }).safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ error: "A project name between 1 and 160 characters is required" });
    const project = await withTransaction((client) => projectRepo.create(client, { userId: req.auth.userId, name: parsed.data.name }));
    return res.status(201).json(project);
  }));

  app.delete("/api/projects/:id", authRequired, asyncHandler(async (req, res) => {
    if (!uuidPattern.test(req.params.id)) return res.status(400).json({ error: "Invalid project id" });
    const deleted = await withTransaction(async (client) => {
      if (!await projectRepo.softDelete(client, { id: req.params.id, userId: req.auth.userId })) return false;
      await auditRepo.write(client, { actorUserId: req.auth.userId, action: "project.delete", entityType: "project", entityId: req.params.id, requestId: req.id });
      return true;
    });
    if (!deleted) return res.status(404).json({ error: "Project not found" });
    return res.status(204).send();
  }));
}

module.exports = { registerLayoutRoutes };
