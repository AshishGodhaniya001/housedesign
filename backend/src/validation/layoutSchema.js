const { z } = require("zod");

const geometryItem = z.record(z.string(), z.unknown());

const layoutRequestSchema = z.object({
  name: z.string().trim().min(1).max(160).default("Untitled Layout"),
  floors: z.coerce.number().int().min(1).max(100).default(1),
  rooms: z.array(geometryItem).max(1000).default([]),
  structures: z.array(geometryItem).max(2000).default([]),
  projectId: z.string().uuid().nullable().optional(),
}).strict();

function validateLayoutRequest(body) {
  const parsed = layoutRequestSchema.safeParse(body || {});
  if (!parsed.success) {
    const error = new Error(parsed.error.issues.map((issue) => `${issue.path.join(".") || "body"}: ${issue.message}`).join("; "));
    error.statusCode = 400;
    throw error;
  }
  const value = parsed.data;
  return {
    ...value,
    data: { schema_version: 1, rooms: value.rooms, structures: value.structures },
    schemaVersion: 1,
  };
}

module.exports = { layoutRequestSchema, validateLayoutRequest };
