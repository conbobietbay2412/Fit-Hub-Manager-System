import { buildApp } from './app';
import { pool } from './config/db';
import { env } from './config/env';

async function start() {
  const app = buildApp();

  const shutdown = async () => {
    await app.close();
    await pool.end();
    process.exit(0);
  };

  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);

  try {
    await app.listen({ port: env.port, host: '0.0.0.0' });
    app.log.info(`FitLife Hub Backend listening on http://localhost:${env.port}`);
  } catch (err) {
    app.log.error(err);
    process.exit(1);
  }
}

start();
