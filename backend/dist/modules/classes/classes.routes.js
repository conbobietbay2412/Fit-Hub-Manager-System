"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.classesRoutes = classesRoutes;
const zod_1 = require("zod");
const db_1 = require("../../config/db");
const auth_1 = require("../../middlewares/auth");
const createClassSchema = zod_1.z.object({
    tenLop: zod_1.z.string().trim().min(2, 'Tên lớp tối thiểu 2 ký tự').max(150),
    maPhong: zod_1.z.string().trim().min(1, 'Vui lòng chọn phòng tập'),
    maDV: zod_1.z.string().trim().min(1, 'Vui lòng chọn gói dịch vụ lớp cố định'),
    soLuongToiDa: zod_1.z.coerce.number().int().min(1, 'Sĩ số tối đa phải >= 1'),
    ngayBatDau: zod_1.z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày bắt đầu không hợp lệ'),
    ngayKetThuc: zod_1.z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày kết thúc không hợp lệ'),
});
const registerClassSchema = zod_1.z.object({
    maLopHoc: zod_1.z.string().trim().min(1, 'Vui lòng chọn lớp học'),
    maGoiDaMua: zod_1.z.string().trim().min(1, 'Vui lòng chọn gói lớp cố định'),
    ngayDangKy: zod_1.z
        .string()
        .regex(/^\d{4}-\d{2}-\d{2}$/)
        .optional(),
});
const transferClassSchema = zod_1.z.object({
    maLopHocMoi: zod_1.z.string().trim().min(1, 'Vui lòng chọn lớp học mới'),
    ngayChuyen: zod_1.z
        .string()
        .regex(/^\d{4}-\d{2}-\d{2}$/)
        .optional(),
});
async function classesRoutes(app) {
    // Danh sách lớp học, buổi học & metadata phòng/gói lớp
    app.get('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN', 'HLV')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN } = request.query;
        const effectiveCN = request.user.maCN || maCN || null;
        const data = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            if (request.user.roleGroup === 'HLV') {
                const sessionsRes = await client.query(`SELECT MaBuoiHoc AS "maBuoiHoc",
                    MaLopHoc AS "maLopHoc",
                    TenLop AS "tenLop",
                    MaPhong AS "maPhong",
                    NgayHoc AS "ngayHoc",
                    GioBatDau AS "gioBatDau",
                    GioKetThuc AS "gioKetThuc",
                    TrangThai AS "trangThai"
             FROM v_hlv_buoi_day_cua_toi
             ORDER BY NgayHoc DESC, GioBatDau DESC
             LIMIT 60`);
                return {
                    classes: [],
                    sessions: sessionsRes.rows,
                    rooms: [],
                    classServices: [],
                    branches: [],
                };
            }
            const cnFilter = effectiveCN ? 'WHERE MaCN = $1' : '';
            const cnParams = effectiveCN ? [effectiveCN] : [];
            const [classesRes, sessionsRes, roomsRes, branchesRes] = await Promise.all([
                client.query(`SELECT MaLopHoc AS "maLopHoc",
                    TenLop AS "tenLop",
                    MaPhong AS "maPhong",
                    MaCN AS "maCN",
                    MaDV AS "maDV",
                    SoLuongToiDa AS "soLuongToiDa",
                    SoLuongDaDangKy AS "soLuongDaDangKy",
                    SucChua AS "sucChua",
                    NgayBatDau AS "ngayBatDau",
                    NgayKetThuc AS "ngayKetThuc"
             FROM v_lop_hoc_chi_nhanh
             ${cnFilter}
             ORDER BY NgayBatDau DESC, MaLopHoc DESC
             LIMIT 60`, cnParams),
                client.query(`SELECT MaBuoiHoc AS "maBuoiHoc",
                    MaLopHoc AS "maLopHoc",
                    TenLop AS "tenLop",
                    MaPhong AS "maPhong",
                    TenPhong AS "tenPhong",
                    MaCN AS "maCN",
                    MaHLV AS "maHLV",
                    TenHLV AS "tenHLV",
                    NgayHoc AS "ngayHoc",
                    GioBatDau AS "gioBatDau",
                    GioKetThuc AS "gioKetThuc",
                    TrangThai AS "trangThai"
             FROM v_buoihoc_chi_nhanh
             ${cnFilter}
             ORDER BY NgayHoc DESC, GioBatDau DESC
             LIMIT 60`, cnParams),
                client.query(`SELECT MaCN AS "maCN",
                    TenCN AS "tenCN",
                    MaPhong AS "maPhong",
                    TenPhong AS "tenPhong",
                    LoaiPhong AS "loaiPhong",
                    SucChua AS "sucChua"
             FROM v_chinhanh_phongtap
             ${cnFilter ? `${cnFilter} AND MaPhong IS NOT NULL` : 'WHERE MaPhong IS NOT NULL'}
             ORDER BY MaCN, MaPhong`, cnParams),
                client.query(`SELECT DISTINCT MaCN AS "maCN", TenCN AS "tenCN"
             FROM v_chinhanh_phongtap
             ORDER BY MaCN`),
            ]);
            let classServices = [];
            if (request.user.roleGroup === 'QLT' || request.user.roleGroup === 'QLCN') {
                const svcRes = await client.query(`SELECT MaSPDV AS "maSPDV", TenSPDV AS "tenSPDV", ThoiHan AS "thoiHan"
             FROM v_sanpham_dichvu
             WHERE HinhThucSuDung = 'Lớp cố định'
             ORDER BY MaSPDV`);
                classServices = svcRes.rows;
            }
            return {
                classes: classesRes.rows,
                sessions: sessionsRes.rows,
                rooms: roomsRes.rows,
                classServices,
                branches: branchesRes.rows,
            };
        });
        return reply.send({
            success: true,
            data,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Tra cứu gói Lớp cố định của hội viên
    app.get('/member-packages/:maHV', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { maHV } = request.params;
        const packages = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT MaGoiDaMua AS "maGoiDaMua",
                  MaDV AS "maDV",
                  TenSPDV AS "tenSPDV",
                  HinhThucSuDung AS "hinhThucSuDung",
                  NgayKichHoat AS "ngayKichHoat",
                  NgayHetHan AS "ngayHetHan",
                  TrangThai AS "trangThai"
           FROM v_goi_da_mua_chi_nhanh
           WHERE MaHV = $1
             AND HinhThucSuDung = 'Lớp cố định'
             AND TrangThai IN ('Đang dùng', 'Chưa kích hoạt')
           ORDER BY CASE TrangThai WHEN 'Đang dùng' THEN 1 ELSE 2 END`, [maHV]);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: packages,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Mở lớp học mới qua fn_mo_lop_hoc (QLT, QLCN)
    app.post('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = createClassSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin lớp học không hợp lệ.',
                },
            });
        }
        const d = parsed.data;
        const maLopHoc = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT fn_mo_lop_hoc($1, $2, $3, $4, $5::DATE, $6::DATE) AS "maLopHoc"`, [d.tenLop, d.maPhong, d.maDV, d.soLuongToiDa, d.ngayBatDau, d.ngayKetThuc]);
            return res.rows[0]?.maLopHoc;
        });
        return reply.status(201).send({
            success: true,
            data: { maLopHoc },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Đăng ký lớp qua fn_dang_ky_lop (QLT, QLCN, LETAN)
    app.post('/register', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = registerClassSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin đăng ký lớp không hợp lệ.',
                },
            });
        }
        const maDangKy = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT fn_dang_ky_lop($1, $2, COALESCE($3::DATE, CURRENT_DATE)) AS "maDangKy"`, [parsed.data.maLopHoc, parsed.data.maGoiDaMua, parsed.data.ngayDangKy || null]);
            return res.rows[0]?.maDangKy;
        });
        return reply.status(201).send({
            success: true,
            data: { maDangKy },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Hủy đăng ký lớp qua fn_huy_dang_ky_lop (QLT, QLCN, LETAN)
    app.post('/registrations/:maDangKy/cancel', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { maDangKy } = request.params;
        await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            await client.query(`SELECT fn_huy_dang_ky_lop($1)`, [maDangKy]);
        });
        return reply.send({
            success: true,
            data: { maDangKy, trangThai: 'Đã hủy chỗ' },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Chuyển lớp qua fn_chuyen_lop (QLT, QLCN, LETAN)
    app.post('/registrations/:maDangKy/transfer', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { maDangKy } = request.params;
        const parsed = transferClassSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin chuyển lớp không hợp lệ.',
                },
            });
        }
        const maDangKyMoi = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT fn_chuyen_lop($1, $2, COALESCE($3::DATE, CURRENT_DATE)) AS "maDangKyMoi"`, [maDangKy, parsed.data.maLopHocMoi, parsed.data.ngayChuyen || null]);
            return res.rows[0]?.maDangKyMoi;
        });
        return reply.send({
            success: true,
            data: { maDangKyCu: maDangKy, maDangKyMoi },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
}
