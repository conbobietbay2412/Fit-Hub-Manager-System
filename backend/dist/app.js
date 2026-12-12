"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.buildApp = buildApp;
const cors_1 = __importDefault(require("@fastify/cors"));
const jwt_1 = __importDefault(require("@fastify/jwt"));
const fastify_1 = __importDefault(require("fastify"));
const env_1 = require("./config/env");
const auth_routes_1 = require("./modules/auth/auth.routes");
const checkin_routes_1 = require("./modules/checkin/checkin.routes");
const classes_routes_1 = require("./modules/classes/classes.routes");
const health_routes_1 = require("./modules/health/health.routes");
const inventory_routes_1 = require("./modules/inventory/inventory.routes");
const members_routes_1 = require("./modules/members/members.routes");
const pos_routes_1 = require("./modules/pos/pos.routes");
const pt_schedule_routes_1 = require("./modules/pt-schedule/pt-schedule.routes");
const reports_routes_1 = require("./modules/reports/reports.routes");
const staff_routes_1 = require("./modules/staff/staff.routes");
const pg_error_1 = require("./utils/pg-error");
function buildApp() {
    const app = (0, fastify_1.default)({
        logger: env_1.env.nodeEnv === 'development',
    });
    app.register(cors_1.default, {
        origin: env_1.env.corsOrigin,
        credentials: true,
    });
    app.register(jwt_1.default, {
        secret: env_1.env.jwtSecret,
    });
    // Bộ xử lý lỗi tập trung: ánh xạ SQLSTATE PostgreSQL -> HTTP 400/403/404/409
    app.setErrorHandler((error, _request, reply) => {
        const mapped = (0, pg_error_1.mapPgError)(error);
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
        const statusCode = typeof error.statusCode === 'number'
            ? error.statusCode
            : 500;
        return reply.status(statusCode).send({
            success: false,
            error: {
                code: 'INTERNAL_ERROR',
                message: error instanceof Error ? error.message : 'Lỗi hệ thống không xác định.',
            },
        });
    });
    app.register(health_routes_1.healthRoutes, { prefix: '/api/v1' });
    app.register(auth_routes_1.authRoutes, { prefix: '/api/v1/auth' });
    app.register(members_routes_1.membersRoutes, { prefix: '/api/v1/members' });
    app.register(checkin_routes_1.checkinRoutes, { prefix: '/api/v1/checkin' });
    app.register(pos_routes_1.posRoutes, { prefix: '/api/v1/pos' });
    app.register(pt_schedule_routes_1.ptScheduleRoutes, { prefix: '/api/v1/pt-schedule' });
    app.register(classes_routes_1.classesRoutes, { prefix: '/api/v1/classes' });
    app.register(inventory_routes_1.inventoryRoutes, { prefix: '/api/v1/inventory' });
    app.register(staff_routes_1.staffRoutes, { prefix: '/api/v1/staff' });
    app.register(reports_routes_1.reportsRoutes, { prefix: '/api/v1/reports' });
    return app;
}
