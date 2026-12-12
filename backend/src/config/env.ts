import dotenv from 'dotenv';
import path from 'path';

dotenv.config({ path: path.resolve(__dirname, '../../.env') });

export const env = {
  port: Number(process.env.PORT || 4000),
  nodeEnv: process.env.NODE_ENV || 'development',
  jwtSecret: process.env.JWT_SECRET || 'fitlife_hub_dev_secret',
  corsOrigin: process.env.CORS_ORIGIN || 'http://localhost:5173',
  pg: {
    host: process.env.PGHOST || 'localhost',
    port: Number(process.env.PGPORT || 5432),
    database: process.env.PGDATABASE || 'fitlife_hub',
    user: process.env.PGUSER || 'postgres',
    password: process.env.PGPASSWORD || '123456',
    max: Number(process.env.PGPOOL_MAX || 20),
  },
} as const;
