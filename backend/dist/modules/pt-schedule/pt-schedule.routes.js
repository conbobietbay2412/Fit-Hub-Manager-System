"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.ptScheduleRoutes = ptScheduleRoutes;
const zod_1 = require("zod");
const db_1 = require("../../config/db");
const auth_1 = require("../../middlewares/auth");
const bookPtSchema = zod_1.z.object({
    maHV: zod_1.z.string().trim().min(1, 'Vui lòng chọn hội viên'),
    maGoiDaMua: zod_1.z.string().trim().min(1, 'Vui lòng chọn gói PT 1:1'),
    maPT: zod_1.z.string().trim().min(1, 'Vui lòng chọn huấn luyện viên'),
    maCN: zod_1.z.string().trim().optional(),
    ngayTap: zod_1.z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày tập phải theo định dạng YYYY-MM-DD'),
    batDau: zod_1.z.string().regex(/^\d{2}:\d{2}(:\d{2})?$/, 'Giờ bắt đầu không hợp lệ (HH:MM)'),
    ketThuc: zod_1.z.string().regex(/^\d{2}:\d{2}(:\d{2})?$/, 'Giờ kết thúc không hợp lệ (HH:MM)'),
});
async function ptScheduleRoutes(app) {
    // Danh sách chi nhánh & PT khả dụng theo role
    app.get('/meta', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN', 'HLV')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN } = request.query;
        const targetCN = request.user.maCN || maCN || 'CN01';
        const data = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const branchRes = await client.query(`SELECT DISTINCT MaCN AS "maCN", TenCN AS "tenCN"
           FROM v_chinhanh_phongtap
           ORDER BY MaCN`);
            let pts = [];
            if (request.user.roleGroup === 'QLT' || request.user.roleGroup === 'QLCN') {
                const ptRes = await client.query(`SELECT MaNV AS "maNV", TenNV AS "tenNV", MaCN AS "maCN"
             FROM v_nhanvien_chi_nhanh
             WHERE MaVaiTro = 'GYM' AND TrangThai = 'Đang làm'
               AND ($1::VARCHAR IS NULL OR MaCN = $1)
             ORDER BY MaNV`, [targetCN]);
                pts = ptRes.rows;
            }
            else if (request.user.roleGroup === 'LETAN') {
                const ptRes = await client.query(`SELECT DISTINCT MaPT AS "maNV", MaCN AS "maCN"
             FROM v_lichhen_chi_nhanh
             ORDER BY MaPT`);
                pts = ptRes.rows.map((r) => ({ maNV: r.maNV, tenNV: `PT ${r.maNV}`, maCN: r.maCN }));
            }
            else {
                pts = [{ maNV: request.user.maNV, tenNV: request.user.tenNV, maCN: request.user.maCN }];
            }
            return {
                branches: branchRes.rows,
                pts,
            };
        });
        return reply.send({
            success: true,
            data,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Tra cứu gói PT 1:1 của hội viên để đặt lịch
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
                  SoBuoiConLai AS "soBuoiConLai",
                  TrangThai AS "trangThai"
           FROM v_goi_da_mua_chi_nhanh
           WHERE MaHV = $1
             AND HinhThucSuDung = 'Kèm PT 1:1'
             AND TrangThai IN ('Đang dùng', 'Chưa kích hoạt')
           ORDER BY CASE TrangThai WHEN 'Đang dùng' THEN 1 ELSE 2 END, NgayHetHan ASC NULLS LAST`, [maHV]);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: packages,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Danh sách lịch hẹn PT 1:1 (HLV chỉ xem từ v_hlv_lich_cua_toi; QLT/QLCN/LETAN xem từ v_lichhen_chi_nhanh)
    app.get('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN', 'HLV')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN, maPT, ngay, trangThai, q } = request.query;
        const items = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const conditions = [];
            const params = [];
            if (ngay && ngay.trim().length > 0) {
                params.push(ngay.trim());
                conditions.push(`NgayTap = $${params.length}::DATE`);
            }
            if (trangThai && trangThai.trim().length > 0) {
                params.push(trangThai.trim());
                conditions.push(`TrangThai = $${params.length}`);
            }
            if (q && q.trim().length > 0) {
                params.push(`%${q.trim()}%`);
                const idx = params.length;
                conditions.push(`(MaLichHen ILIKE $${idx} OR MaHV ILIKE $${idx} OR TenHV ILIKE $${idx})`);
            }
            if (request.user.roleGroup === 'HLV') {
                const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
                const res = await client.query(`SELECT MaLichHen AS "maLichHen",
                    MaPT AS "maPT",
                    MaHV AS "maHV",
                    TenHV AS "tenHV",
                    NULL::VARCHAR AS "maGoiDaMua",
                    MaCN AS "maCN",
                    NgayTap AS "ngayTap",
                    BatDau AS "batDau",
                    KetThuc AS "ketThuc",
                    TrangThai AS "trangThai"
             FROM v_hlv_lich_cua_toi
             ${whereClause}
             ORDER BY NgayTap DESC, BatDau DESC
             LIMIT 60`, params);
                return res.rows;
            }
            const effectiveCN = request.user.maCN || maCN;
            if (effectiveCN && effectiveCN.trim().length > 0) {
                params.push(effectiveCN.trim());
                conditions.push(`MaCN = $${params.length}`);
            }
            if (maPT && maPT.trim().length > 0) {
                params.push(maPT.trim());
                conditions.push(`MaPT = $${params.length}`);
            }
            const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
            const res = await client.query(`SELECT MaLichHen AS "maLichHen",
                  MaPT AS "maPT",
                  MaHV AS "maHV",
                  TenHV AS "tenHV",
                  MaGoiDaMua AS "maGoiDaMua",
                  MaCN AS "maCN",
                  NgayTap AS "ngayTap",
                  BatDau AS "batDau",
                  KetThuc AS "ketThuc",
                  TrangThai AS "trangThai"
           FROM v_lichhen_chi_nhanh
           ${whereClause}
           ORDER BY NgayTap DESC, BatDau DESC
           LIMIT 60`, params);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: items,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Đặt lịch hẹn PT 1:1 qua fn_dat_lich_pt(...) — DB tự chặn GiST Overbooking (SQLSTATE 23P01 -> HTTP 409)
    app.post('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = bookPtSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin lịch hẹn không hợp lệ.',
                },
            });
        }
        const targetCN = request.user.maCN || parsed.data.maCN;
        if (!targetCN) {
            return reply.status(400).send({
                success: false,
                error: { code: 'BRANCH_REQUIRED', message: 'Tài khoản QLT vui lòng chọn chi nhánh đặt lịch.' },
            });
        }
        const maLichHen = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT fn_dat_lich_pt($1, $2, $3, $4, $5::DATE, $6::TIME, $7::TIME) AS "maLichHen"`, [
                parsed.data.maHV,
                parsed.data.maGoiDaMua,
                parsed.data.maPT,
                targetCN,
                parsed.data.ngayTap,
                parsed.data.batDau,
                parsed.data.ketThuc,
            ]);
            return res.rows[0]?.maLichHen;
        });
        return reply.status(201).send({
            success: true,
            data: { maLichHen },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Hủy lịch hẹn PT qua fn_huy_lich_pt(...)
    app.post('/:maLichHen/cancel', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const { maLichHen } = request.params;
        await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            await client.query(`SELECT fn_huy_lich_pt($1)`, [maLichHen]);
        });
        return reply.send({
            success: true,
            data: { maLichHen, trangThai: 'Đã hủy' },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Xác nhận hoàn thành buổi PT qua fn_xac_nhan_hoan_thanh_pt(...)
    app.post('/:maLichHen/complete', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'HLV')] }, async (request, reply) => {
        const start = performance.now();
        const { maLichHen } = request.params;
        await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            await client.query(`SELECT fn_xac_nhan_hoan_thanh_pt($1)`, [maLichHen]);
        });
        return reply.send({
            success: true,
            data: { maLichHen, trangThai: 'Đã hoàn thành' },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
}
