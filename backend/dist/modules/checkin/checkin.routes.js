"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.checkinRoutes = checkinRoutes;
const zod_1 = require("zod");
const db_1 = require("../../config/db");
const auth_1 = require("../../middlewares/auth");
function parseQrOrLookupInput(raw) {
    const trimmed = raw.trim();
    if (!trimmed)
        return '';
    // Hỗ trợ QR dạng JSON {"maHV":"HV00001"} hoặc {"sdt":"09..."}
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
        try {
            const obj = JSON.parse(trimmed);
            return (obj.maHV || obj.MaHV || obj.sdt || obj.SoDienThoai || trimmed).trim();
        }
        catch {
            return trimmed;
        }
    }
    // Hỗ trợ QR dạng FITLIFE:HV00001
    if (trimmed.toUpperCase().startsWith('FITLIFE:')) {
        return trimmed.slice('FITLIFE:'.length).trim();
    }
    return trimmed;
}
const checkinSchema = zod_1.z.object({
    maHVHoacSdt: zod_1.z.string().trim().min(1, 'Vui lòng nhập Mã HV hoặc SĐT'),
    maCN: zod_1.z.string().trim().optional(),
    maGoiDaMua: zod_1.z.string().trim().min(1, 'Vui lòng chọn gói dịch vụ'),
    mode: zod_1.z.enum(['COUNTER', 'QR_GATE']).default('QR_GATE'),
    cuaKiemSoat: zod_1.z.string().trim().optional(),
    maLichHenPT: zod_1.z.string().trim().optional().nullable(),
    maBuoiHoc: zod_1.z.string().trim().optional().nullable(),
});
async function checkinRoutes(app) {
    // Danh sách chi nhánh được phép thao tác (phục vụ QLT chọn chi nhánh tại quầy)
    app.get('/branches', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const branches = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT DISTINCT MaCN AS "maCN", TenCN AS "tenCN", DiaChi AS "diaChi"
           FROM v_chinhanh_phongtap
           ORDER BY MaCN`);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: branches,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Tra cứu hội viên & gói tập hợp lệ qua QR / MaHV / SĐT
    app.get('/lookup', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { q } = request.query;
        const keyword = parseQrOrLookupInput(q || '');
        if (!keyword) {
            return reply.status(400).send({
                success: false,
                error: { code: 'VALIDATION_ERROR', message: 'Vui lòng nhập Mã HV, SĐT hoặc quét mã QR.' },
            });
        }
        const data = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const memberRes = await client.query(`SELECT MaHV AS "maHV",
                  TenHV AS "tenHV",
                  SoDienThoai AS "soDienThoai",
                  GioiTinh AS "gioiTinh",
                  MaHangHienTai AS "maHangHienTai",
                  TenHang AS "tenHang",
                  TongDiem AS "tongDiem",
                  LanCheckInCuoi AS "lanCheckInCuoi"
           FROM v_hoivien_co_ban
           WHERE MaHV = $1 OR SoDienThoai = $1
           LIMIT 1`, [keyword]);
            if (memberRes.rows.length === 0) {
                return null;
            }
            const member = memberRes.rows[0];
            const [pkgRes, openCiRes, ptRes, classRes, recentCiRes] = await Promise.all([
                client.query(`SELECT MaGoiDaMua AS "maGoiDaMua",
                    MaDV AS "maDV",
                    TenSPDV AS "tenSPDV",
                    ThoiHan AS "thoiHan",
                    HinhThucSuDung AS "hinhThucSuDung",
                    NgayKichHoat AS "ngayKichHoat",
                    NgayHetHan AS "ngayHetHan",
                    SoBuoiConLai AS "soBuoiConLai",
                    TrangThai AS "trangThai"
             FROM v_goi_da_mua_chi_nhanh
             WHERE MaHV = $1
               AND TrangThai IN ('Đang dùng', 'Chưa kích hoạt')
             ORDER BY CASE TrangThai WHEN 'Đang dùng' THEN 1 ELSE 2 END,
                      NgayHetHan ASC NULLS LAST`, [member.maHV]),
                client.query(`SELECT MaCheckIn AS "maCheckIn",
                    MaCN AS "maCN",
                    ThoiGianVao AS "thoiGianVao",
                    CuaKiemSoat AS "cuaKiemSoat",
                    MaLeTan AS "maLeTan",
                    MaGoiDaMua AS "maGoiDaMua"
             FROM v_checkin_chi_nhanh
             WHERE MaHV = $1 AND ThoiGianRa IS NULL
             ORDER BY ThoiGianVao DESC
             LIMIT 1`, [member.maHV]),
                client.query(`SELECT MaLichHen AS "maLichHen",
                    MaPT AS "maPT",
                    MaGoiDaMua AS "maGoiDaMua",
                    MaCN AS "maCN",
                    NgayTap AS "ngayTap",
                    BatDau AS "batDau",
                    KetThuc AS "ketThuc",
                    TrangThai AS "trangThai"
             FROM v_lichhen_chi_nhanh
             WHERE MaHV = $1 AND NgayTap = CURRENT_DATE AND TrangThai = 'Đã đặt'
             ORDER BY BatDau`, [member.maHV]),
                client.query(`SELECT MaBuoiHoc AS "maBuoiHoc",
                    MaLopHoc AS "maLopHoc",
                    TenLop AS "tenLop",
                    TenPhong AS "tenPhong",
                    MaCN AS "maCN",
                    TenHLV AS "tenHLV",
                    NgayHoc AS "ngayHoc",
                    GioBatDau AS "gioBatDau",
                    GioKetThuc AS "gioKetThuc",
                    TrangThai AS "trangThai"
             FROM v_buoihoc_chi_nhanh
             WHERE NgayHoc = CURRENT_DATE AND TrangThai IN ('Chưa diễn ra', 'Đã dạy')
             ORDER BY GioBatDau`, []),
                client.query(`SELECT MaCheckIn AS "maCheckIn",
                    MaCN AS "maCN",
                    ThoiGianVao AS "thoiGianVao",
                    ThoiGianRa AS "thoiGianRa",
                    CuaKiemSoat AS "cuaKiemSoat",
                    MaLeTan AS "maLeTan",
                    MaGoiDaMua AS "maGoiDaMua"
             FROM v_checkin_chi_nhanh
             WHERE MaHV = $1
             ORDER BY ThoiGianVao DESC
             LIMIT 5`, [member.maHV]),
            ]);
            return {
                member,
                packages: pkgRes.rows,
                openCheckIn: openCiRes.rows[0] || null,
                todayPtAppointments: ptRes.rows,
                todayClassSessions: classRes.rows,
                recentCheckins: recentCiRes.rows,
            };
        });
        if (!data) {
            return reply.status(404).send({
                success: false,
                error: {
                    code: 'MEMBER_NOT_FOUND',
                    message: `Không tìm thấy hội viên với mã/SĐT "${keyword}".`,
                },
            });
        }
        return reply.send({
            success: true,
            data,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Danh sách hội viên đang tập trong phòng (ThoiGianRa IS NULL)
    app.get('/active', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN } = request.query;
        const items = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const params = [];
            let branchFilter = '';
            if (maCN && maCN.trim().length > 0) {
                params.push(maCN.trim());
                branchFilter = `AND ci.MaCN = $${params.length}`;
            }
            const res = await client.query(`SELECT ci.MaCheckIn AS "maCheckIn",
                  ci.MaHV AS "maHV",
                  hv.TenHV AS "tenHV",
                  hv.SoDienThoai AS "soDienThoai",
                  hv.TenHang AS "tenHang",
                  ci.MaCN AS "maCN",
                  ci.ThoiGianVao AS "thoiGianVao",
                  ci.CuaKiemSoat AS "cuaKiemSoat",
                  ci.MaLeTan AS "maLeTan",
                  ci.MaGoiDaMua AS "maGoiDaMua"
           FROM v_checkin_chi_nhanh ci
           JOIN v_hoivien_co_ban hv ON hv.MaHV = ci.MaHV
           WHERE ci.ThoiGianRa IS NULL ${branchFilter}
           ORDER BY ci.ThoiGianVao DESC
           LIMIT 50`, params);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: items,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Lịch sử Check-in / Check-out gần đây
    app.get('/history', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN } = request.query;
        const items = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const params = [];
            let branchFilter = '';
            if (maCN && maCN.trim().length > 0) {
                params.push(maCN.trim());
                branchFilter = `WHERE ci.MaCN = $${params.length}`;
            }
            const res = await client.query(`SELECT ci.MaCheckIn AS "maCheckIn",
                  ci.MaHV AS "maHV",
                  hv.TenHV AS "tenHV",
                  hv.SoDienThoai AS "soDienThoai",
                  ci.MaCN AS "maCN",
                  ci.ThoiGianVao AS "thoiGianVao",
                  ci.ThoiGianRa AS "thoiGianRa",
                  ci.CuaKiemSoat AS "cuaKiemSoat",
                  ci.MaLeTan AS "maLeTan",
                  ci.MaGoiDaMua AS "maGoiDaMua"
           FROM v_checkin_chi_nhanh ci
           JOIN v_hoivien_co_ban hv ON hv.MaHV = ci.MaHV
           ${branchFilter}
           ORDER BY ci.ThoiGianVao DESC
           LIMIT 30`, params);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: items,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Thực hiện Check-in nguyên tử qua fn_checkin(...)
    app.post('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = checkinSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin check-in không hợp lệ.',
                },
            });
        }
        const { maHVHoacSdt, maCN, maGoiDaMua, mode, cuaKiemSoat, maLichHenPT, maBuoiHoc } = parsed.data;
        const targetMaCN = request.user.maCN || maCN;
        if (!targetMaCN) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'BRANCH_REQUIRED',
                    message: 'Tài khoản QLT vui lòng chọn chi nhánh thực hiện check-in.',
                },
            });
        }
        const maLeTan = mode === 'COUNTER' ? request.user.maNV : null;
        const gate = mode === 'QR_GATE' ? cuaKiemSoat || 'Cổng QR 01' : null;
        const normalizedInput = parseQrOrLookupInput(maHVHoacSdt);
        const result = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT o_macheckin AS "maCheckIn",
                  o_masudung AS "maSuDung",
                  o_sobuoiconlai AS "soBuoiConLai",
                  o_trangthaigoi AS "trangThaiGoi"
           FROM fn_checkin($1, $2, $3, $4, $5, $6, $7)`, [
                normalizedInput,
                targetMaCN,
                maGoiDaMua,
                maLeTan,
                gate,
                maLichHenPT || null,
                maBuoiHoc || null,
            ]);
            return res.rows[0];
        });
        return reply.status(201).send({
            success: true,
            data: result,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Thực hiện Check-out qua fn_checkout(...)
    app.post('/:maCheckIn/checkout', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { maCheckIn } = request.params;
        const result = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT fn_checkout($1) AS "thoiGianRa"`, [maCheckIn]);
            return res.rows[0];
        });
        return reply.send({
            success: true,
            data: {
                maCheckIn,
                thoiGianRa: result?.thoiGianRa,
            },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
}
