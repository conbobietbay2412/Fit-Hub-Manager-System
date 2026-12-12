"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const app_1 = require("./app");
const db_1 = require("./config/db");
const env_1 = require("./config/env");
async function start() {
    const app = (0, app_1.buildApp)();
    const shutdown = async () => {
        await app.close();
        await db_1.pool.end();
        process.exit(0);
    };
    process.on('SIGINT', shutdown);
    process.on('SIGTERM', shutdown);
    try {
        await app.listen({ port: env_1.env.port, host: '0.0.0.0' });
        app.log.info(`FitLife Hub Backend listening on http://localhost:${env_1.env.port}`);
    }
    catch (err) {
        app.log.error(err);
        process.exit(1);
    }
}
start();
