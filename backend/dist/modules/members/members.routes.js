"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.membersRoutes = membersRoutes;
const zod_1 = require("zod");
const db_1 = require("../../config/db");
const auth_1 = require("../../middlewares/auth");
const listQuerySchema = zod_1.z.object({
    q: zod_1.z.string().trim().optional(),
    hang: zod_1.z.string().trim().optional(),
    page: zod_1.z.coerce.number().int().min(1).default(1),
    limit: zod_1.z.coerce.number().int().min(1).max(100).default(20),
});
const registerMemberSchema = zod_1.z.object({
    tenHV: zod_1.z.string().trim().min(2, 'Tên hội viên tối thiểu 2 ký tự').max(100),
    soDienThoai: zod_1.z
        .string()
        .trim()
        .regex(/^0\d{9,10}$/, 'Số điện thoại không hợp lệ (10-11 chữ số, bắt đầu bằng 0)'),
    cccd: zod_1.z
        .string()
        .trim()
        .regex(/^\d{9,12}$/, 'CCCD/CMND phải gồm 9-12 chữ số'),
    gioiTinh: zod_1.z.enum(['Nam', 'Nữ']),
    email: zod_1.z.string().trim().email('Email không hợp lệ').optional().or(zod_1.z.literal('')),
    ngaySinh: zod_1.z
        .string()
        .regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày sinh phải theo định dạng YYYY-MM-DD')
        .optional()
        .or(zod_1.z.literal('')),
});
const activatePackageSchema = zod_1.z.object({
    ngayKichHoat: zod_1.z
        .string()
        .regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày kích hoạt phải theo định dạng YYYY-MM-DD')
        .optional(),
});
async function membersRoutes(app) {
    // Danh sách & tìm kiếm hội viên (đọc qua v_hoivien_co_ban - tự động ẩn CCCD, Email)
    app.get('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = listQuerySchema.safeParse(request.query);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Tham số tìm kiếm không hợp lệ.',
                },
            });
        }
        const { q, hang, page, limit } = parsed.data;
        const offset = (page - 1) * limit;
        const data = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const conditions = [];
            const params = [];
            if (q && q.length > 0) {
                params.push(`%${q}%`);
                const idx = params.length;
                conditions.push(`(MaHV ILIKE $${idx} OR TenHV ILIKE $${idx} OR SoDienThoai ILIKE $${idx})`);
            }
            if (hang && hang.length > 0) {
                params.push(hang);
                conditions.push(`MaHangHienTai = $${params.length}`);
            }
            const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
            const countRes = await client.query(`SELECT COUNT(*)::text AS total FROM v_hoivien_co_ban ${whereClause}`, params);
            const listParams = [...params, limit, offset];
            const listRes = await client.query(`SELECT MaHV AS "maHV",
                  TenHV AS "tenHV",
                  SoDienThoai AS "soDienThoai",
                  GioiTinh AS "gioiTinh",
                  MaHangHienTai AS "maHangHienTai",
                  TenHang AS "tenHang",
                  TongDiem AS "tongDiem",
                  NgayDangKy AS "ngayDangKy",
                  LanCheckInCuoi AS "lanCheckInCuoi"
           FROM v_hoivien_co_ban
           ${whereClause}
           ORDER BY NgayDangKy DESC, MaHV DESC
           LIMIT $${listParams.length - 1} OFFSET $${listParams.length}`, listParams);
            return {
                items: listRes.rows,
                total: Number(countRes.rows[0]?.total || 0),
                page,
                limit,
            };
        });
        return reply.send({
            success: true,
            data,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Chi tiết hồ sơ hội viên: thông tin cơ bản, lịch sử hạng, danh sách gói, check-in gần nhất
    app.get('/:maHV', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const { maHV } = request.params;
        const data = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const memberRes = await client.query(`SELECT MaHV AS "maHV",
                  TenHV AS "tenHV",
                  SoDienThoai AS "soDienThoai",
                  GioiTinh AS "gioiTinh",
                  MaHangHienTai AS "maHangHienTai",
                  TenHang AS "tenHang",
                  TongDiem AS "tongDiem",
                  NgayDangKy AS "ngayDangKy",
                  LanCheckInCuoi AS "lanCheckInCuoi"
           FROM v_hoivien_co_ban
           WHERE MaHV = $1`, [maHV]);
            if (memberRes.rows.length === 0) {
                return null;
            }
            const packagesRes = await client.query(`SELECT MaGoiDaMua AS "maGoiDaMua",
                  MaHD AS "maHD",
                  MaDV AS "maDV",
                  TenSPDV AS "tenSPDV",
                  ThoiHan AS "thoiHan",
                  SoBuoi AS "soBuoi",
                  HinhThucSuDung AS "hinhThucSuDung",
                  MaCNMua AS "maCNMua",
                  NgayKichHoat AS "ngayKichHoat",
                  NgayHetHan AS "ngayHetHan",
                  SoBuoiConLai AS "soBuoiConLai",
                  TrangThai AS "trangThai"
           FROM v_goi_da_mua_chi_nhanh
           WHERE MaHV = $1
           ORDER BY CASE TrangThai WHEN 'Đang dùng' THEN 1 WHEN 'Chưa kích hoạt' THEN 2 ELSE 3 END,
                    NgayHetHan DESC NULLS LAST`, [maHV]);
            let rankHistory = [];
            let recentCheckins = [];
            if (request.user.roleGroup !== 'NVBH') {
                const rankRes = await client.query(`SELECT MaHang AS "maHang",
                    TenHang AS "tenHang",
                    DiemToiThieu AS "diemToiThieu",
                    NgayDatHang AS "ngayDatHang"
             FROM v_lichsu_hang
             WHERE MaHV = $1
             ORDER BY NgayDatHang DESC, DiemToiThieu DESC`, [maHV]);
                rankHistory = rankRes.rows;
                const ciRes = await client.query(`SELECT MaCheckIn AS "maCheckIn",
                    MaCN AS "maCN",
                    ThoiGianVao AS "thoiGianVao",
                    ThoiGianRa AS "thoiGianRa",
                    CuaKiemSoat AS "cuaKiemSoat",
                    MaLeTan AS "maLeTan",
                    MaGoiDaMua AS "maGoiDaMua"
             FROM v_checkin_chi_nhanh
             WHERE MaHV = $1
             ORDER BY ThoiGianVao DESC
             LIMIT 10`, [maHV]);
                recentCheckins = ciRes.rows;
            }
            return {
                member: memberRes.rows[0],
                packages: packagesRes.rows,
                rankHistory,
                recentCheckins,
            };
        });
        if (!data) {
            return reply.status(404).send({
                success: false,
                error: { code: 'NOT_FOUND', message: `Không tìm thấy hội viên ${maHV}.` },
            });
        }
        return reply.send({
            success: true,
            data,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Đăng ký hội viên mới qua fn_dang_ky_hoi_vien (tự khởi tạo hạng H01 và LichSuHang)
    app.post('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = registerMemberSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin hội viên không hợp lệ.',
                },
            });
        }
        const { tenHV, soDienThoai, cccd, gioiTinh, email, ngaySinh } = parsed.data;
        const created = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT o_mahv AS "maHV",
                  o_tenhv AS "tenHV",
                  o_mahang AS "maHangHienTai",
                  o_ngaydangky AS "ngayDangKy"
           FROM fn_dang_ky_hoi_vien($1, $2, $3, $4, $5, $6)`, [
                tenHV,
                soDienThoai,
                cccd,
                gioiTinh,
                email && email.length > 0 ? email : null,
                ngaySinh && ngaySinh.length > 0 ? ngaySinh : null,
            ]);
            return res.rows[0];
        });
        return reply.status(201).send({
            success: true,
            data: created,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Kích hoạt gói dịch vụ từ 'Chưa kích hoạt' -> 'Đang dùng' qua fn_kich_hoat_goi
    app.post('/packages/:maGoiDaMua/activate', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const { maGoiDaMua } = request.params;
        const parsed = activatePackageSchema.safeParse(request.body || {});
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Ngày kích hoạt không hợp lệ.',
                },
            });
        }
        const activated = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT o_magoidamua AS "maGoiDaMua",
                  o_ngaykichhoat AS "ngayKichHoat",
                  o_ngayhethan AS "ngayHetHan",
                  o_trangthai AS "trangThai"
           FROM fn_kich_hoat_goi($1, COALESCE($2::DATE, CURRENT_DATE))`, [maGoiDaMua, parsed.data.ngayKichHoat || null]);
            return res.rows[0];
        });
        return reply.send({
            success: true,
            data: activated,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
}
