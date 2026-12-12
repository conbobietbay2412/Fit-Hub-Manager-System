"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.healthRoutes = healthRoutes;
const db_1 = require("../../config/db");
async function healthRoutes(app) {
    app.get('/health', async (_request, reply) => {
        const start = performance.now();
        try {
            const dbStats = await (0, db_1.withSystemClient)(async (client) => {
                const res = await client.query(`
          SELECT version() AS db_version,
                 (SELECT COUNT(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                  WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p') AND c.relispartition = false)::text AS table_count,
                 (SELECT COUNT(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                  WHERE n.nspname = 'public' AND c.relkind = 'm')::text AS mv_count,
                 (SELECT COUNT(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                  WHERE n.nspname = 'public' AND c.relkind = 'v')::text AS view_count
        `);
                return res.rows[0];
            });
            return reply.send({
                success: true,
                data: {
                    status: 'ok',
                    database: 'connected',
                    tables: Number(dbStats.table_count),
                    materializedViews: Number(dbStats.mv_count),
                    securityViews: Number(dbStats.view_count),
                    version: dbStats.db_version,
                },
                meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
            });
        }
        catch (err) {
            return reply.status(503).send({
                success: false,
                error: {
                    code: 'DB_UNAVAILABLE',
                    message: err instanceof Error ? err.message : 'Không thể kết nối PostgreSQL.',
                },
                meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
            });
        }
    });
}
