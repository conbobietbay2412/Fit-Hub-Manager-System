import cors from '@fastify/cors';
import jwt from '@fastify/jwt';
import Fastify from 'fastify';
import { env } from './config/env';
import { authRoutes } from './modules/auth/auth.routes';
import { checkinRoutes } from './modules/checkin/checkin.routes';
import { classesRoutes } from './modules/classes/classes.routes';
import { healthRoutes } from './modules/health/health.routes';
import { inventoryRoutes } from './modules/inventory/inventory.routes';
import { membersRoutes } from './modules/members/members.routes';
import { posRoutes } from './modules/pos/pos.routes';
import { ptScheduleRoutes } from './modules/pt-schedule/pt-schedule.routes';
import { reportsRoutes } from './modules/reports/reports.routes';
import { staffRoutes } from './modules/staff/staff.routes';
import { mapPgError } from './utils/pg-error';

export function buildApp() {
  const app = Fastify({
    logger: env.nodeEnv === 'development',
  });

  app.register(cors, {
    origin: env.corsOrigin,
    credentials: true,
  });

  app.register(jwt, {
    secret: env.jwtSecret,
  });

  // Bộ xử lý lỗi tập trung: ánh xạ SQLSTATE PostgreSQL -> HTTP 400/403/404/409
  app.setErrorHandler((error, _request, reply) => {
    const mapped = mapPgError(error);
    if (mapped) {
      return reply.status(mapped.statusCode).send({
        success: false,
        error: {
          code: mapped.code,
          pgCode: mapped.pgCode,
          message: mapped.message,
        },
      });
    }

    const statusCode =
      typeof (error as { statusCode?: number }).statusCode === 'number'
        ? (error as { statusCode: number }).statusCode
        : 500;

    return reply.status(statusCode).send({
      success: false,
      error: {
        code: 'INTERNAL_ERROR',
        message: error instanceof Error ? error.message : 'Lỗi hệ thống không xác định.',
      },
    });
  });

  app.register(healthRoutes, { prefix: '/api/v1' });
  app.register(authRoutes, { prefix: '/api/v1/auth' });
  app.register(membersRoutes, { prefix: '/api/v1/members' });
  app.register(checkinRoutes, { prefix: '/api/v1/checkin' });
  app.register(posRoutes, { prefix: '/api/v1/pos' });
  app.register(ptScheduleRoutes, { prefix: '/api/v1/pt-schedule' });
  app.register(classesRoutes, { prefix: '/api/v1/classes' });
  app.register(inventoryRoutes, { prefix: '/api/v1/inventory' });
  app.register(staffRoutes, { prefix: '/api/v1/staff' });
  app.register(reportsRoutes, { prefix: '/api/v1/reports' });

  return app;
}
