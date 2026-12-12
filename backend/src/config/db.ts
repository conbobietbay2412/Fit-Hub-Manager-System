import { Pool, PoolClient } from 'pg';
import { env } from './env';

export const pool = new Pool({
  host: env.pg.host,
  port: env.pg.port,
  database: env.pg.database,
  user: env.pg.user,
  password: env.pg.password,
  max: env.pg.max,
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
export async function withRoleTransaction<T>(
  pgRole: string,
  fn: (client: PoolClient) => Promise<T>
): Promise<T> {
  if (!SAFE_PG_IDENTIFIER.test(pgRole)) {
    throw new Error(`Invalid PostgreSQL role identifier: ${pgRole}`);
  }

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query(`SET LOCAL ROLE "${pgRole}"`);
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    try {
      await client.query('ROLLBACK');
    } catch {
      // Ignore rollback errors after failed connection/query
    }
    throw err;
  } finally {
    client.release();
  }
}

/**
 * Thực thi truy vấn hệ thống (dùng cho login / health check trước khi có JWT).
 */
export async function withSystemClient<T>(
  fn: (client: PoolClient) => Promise<T>
): Promise<T> {
  const client = await pool.connect();
  try {
    return await fn(client);
  } finally {
    client.release();
  }
}
