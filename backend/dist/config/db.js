"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.pool = void 0;
exports.withRoleTransaction = withRoleTransaction;
exports.withSystemClient = withSystemClient;
const pg_1 = require("pg");
const env_1 = require("./env");
exports.pool = new pg_1.Pool({
    host: env_1.env.pg.host,
    port: env_1.env.pg.port,
    database: env_1.env.pg.database,
    user: env_1.env.pg.user,
    password: env_1.env.pg.password,
    max: env_1.env.pg.max,
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 5_000,
});
const SAFE_PG_IDENTIFIER = /^[a-z_][a-z0-9_]{0,62}$/;
/**
 * Thực thi truy vấn hoặc thủ tục PostgreSQL trong một transaction cô lập
 * với SET LOCAL ROLE <pgRole>, đảm bảo:
 * - Tôn trọng 100% cơ chế security_barrier View và fn_kiem_tra_quyen() của T3.
 * - Tự động COMMIT khi thành công và ROLLBACK khi có ngoại lệ.
 */
async function withRoleTransaction(pgRole, fn) {
    if (!SAFE_PG_IDENTIFIER.test(pgRole)) {
        throw new Error(`Invalid PostgreSQL role identifier: ${pgRole}`);
    }
    const client = await exports.pool.connect();
    try {
        await client.query('BEGIN');
        await client.query(`SET LOCAL ROLE "${pgRole}"`);
        const result = await fn(client);
        await client.query('COMMIT');
        return result;
    }
    catch (err) {
        try {
            await client.query('ROLLBACK');
        }
        catch {
            // Ignore rollback errors after failed connection/query
        }
        throw err;
    }
    finally {
        client.release();
    }
}
/**
 * Thực thi truy vấn hệ thống (dùng cho login / health check trước khi có JWT).
 */
async function withSystemClient(fn) {
    const client = await exports.pool.connect();
    try {
        return await fn(client);
    }
    finally {
        client.release();
    }
}
