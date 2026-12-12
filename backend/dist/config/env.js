"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.env = void 0;
const dotenv_1 = __importDefault(require("dotenv"));
const path_1 = __importDefault(require("path"));
dotenv_1.default.config({ path: path_1.default.resolve(__dirname, '../../.env') });
exports.env = {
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
};
