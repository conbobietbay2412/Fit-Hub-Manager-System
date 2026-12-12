"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.posRoutes = posRoutes;
const zod_1 = require("zod");
const db_1 = require("../../config/db");
const auth_1 = require("../../middlewares/auth");
const createInvoiceSchema = zod_1.z.object({
    maCN: zod_1.z.string().trim().optional(),
    maHV: zod_1.z.string().trim().min(1, 'Vui lòng chọn hội viên'),
    maKM: zod_1.z.string().trim().optional().nullable(),
    items: zod_1.z
        .array(zod_1.z.object({
        MaSPDV: zod_1.z.string().trim().min(1),
        SoLuong: zod_1.z.coerce.number().int().min(1, 'Số lượng phải >= 1'),
    }))
        .min(1, 'Hóa đơn phải có ít nhất 1 sản phẩm hoặc dịch vụ'),
});
const payInvoiceSchema = zod_1.z.object({
    soTien: zod_1.z.coerce.number().min(0, 'Số tiền không hợp lệ'),
    phuongThuc: zod_1.z.enum(['Tiền mặt', 'VNPAY', 'Thẻ', 'Chuyển khoản']),
    maGiaoDich: zod_1.z.string().trim().optional().nullable(),
});
async function posRoutes(app) {
    // Danh mục SP/DV, tồn kho FEFO (LoDangBan) và khuyến mãi hợp lệ
    app.get('/catalog', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN } = request.query;
        const targetCN = request.user.maCN || maCN || 'CN01';
        const data = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const [spRes, stockRes, kmRes, branchRes] = await Promise.all([
                client.query(`SELECT MaSPDV AS "maSPDV",
                    TenSPDV AS "tenSPDV",
                    TenDanhMuc AS "tenDanhMuc",
                    Loai AS "loai",
                    GiaNiemYet AS "giaNiemYet",
                    ThoiHan AS "thoiHan",
                    SoBuoi AS "soBuoi",
                    HinhThucSuDung AS "hinhThucSuDung"
             FROM v_sanpham_dichvu
             ORDER BY Loai, TenDanhMuc, MaSPDV`),
                client.query(`SELECT MaCN AS "maCN",
                    MaLo AS "maLo",
                    MaSP AS "maSP",
                    TenSPDV AS "tenSPDV",
                    HanSuDung AS "hanSuDung",
                    SoLuongTon AS "soLuongTon",
                    LaLoDangBan AS "laLoDangBan"
             FROM v_tonkho_chi_nhanh
             WHERE MaCN = $1 AND SoLuongTon > 0
             ORDER BY MaSP, LaLoDangBan DESC, HanSuDung ASC NULLS LAST`, [targetCN]),
                client.query(`SELECT MaKM AS "maKM",
                    TenKM AS "tenKM",
                    MaCode AS "maCode",
                    PhanTramGiam AS "phanTramGiam",
                    GiamToiDa AS "giamToiDa",
                    GiaToiThieuApDung AS "giaToiThieuApDung",
                    MaHangToiThieu AS "maHangToiThieu",
                    NgayBatDau AS "ngayBatDau",
                    NgayKetThuc AS "ngayKetThuc",
                    SoLuong AS "soLuong",
                    SoLuongDaDung AS "soLuongDaDung",
                    DanhSachChiNhanh AS "danhSachChiNhanh"
             FROM v_khuyenmai_hop_le
             ORDER BY PhanTramGiam DESC`),
                client.query(`SELECT DISTINCT MaCN AS "maCN", TenCN AS "tenCN"
             FROM v_chinhanh_phongtap
             ORDER BY MaCN`),
            ]);
            return {
                maCN: targetCN,
                items: spRes.rows,
                stock: stockRes.rows,
                promotions: kmRes.rows,
                branches: branchRes.rows,
            };
        });
        return reply.send({
            success: true,
            data,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Danh sách hóa đơn & thanh toán theo chi nhánh
    app.get('/invoices', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN, trangThai, q } = request.query;
        const items = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const conditions = [];
            const params = [];
            const effectiveCN = request.user.maCN || maCN;
            if (effectiveCN && effectiveCN.trim().length > 0) {
                params.push(effectiveCN.trim());
                conditions.push(`hd.MaCN = $${params.length}`);
            }
            if (trangThai && trangThai.trim().length > 0) {
                params.push(trangThai.trim());
                conditions.push(`hd.TrangThai = $${params.length}`);
            }
            if (q && q.trim().length > 0) {
                params.push(`%${q.trim()}%`);
                const idx = params.length;
                conditions.push(`(hd.MaHD ILIKE $${idx} OR hd.MaHV ILIKE $${idx} OR hv.TenHV ILIKE $${idx})`);
            }
            const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
            const res = await client.query(`SELECT hd.MaHD AS "maHD",
                  hd.MaHV AS "maHV",
                  hv.TenHV AS "tenHV",
                  hv.SoDienThoai AS "soDienThoai",
                  hv.TenHang AS "tenHang",
                  hd.MaCN AS "maCN",
                  hd.MaNV AS "maNV",
                  hd.NgayLap AS "ngayLap",
                  hd.MaKM AS "maKM",
                  hd.TongHoaDonGoc AS "tongHoaDonGoc",
                  hd.TongHoaDonKhuyenMai AS "tongHoaDonKhuyenMai",
                  hd.TrangThai AS "trangThai",
                  hd.MaThanhToan AS "maThanhToan",
                  hd.SoTien AS "soTien",
                  hd.PhuongThuc AS "phuongThuc",
                  hd.ThoiGianThanhToan AS "thoiGianThanhToan",
                  hd.TrangThaiThanhToan AS "trangThaiThanhToan"
           FROM v_hoadon_chi_nhanh hd
           JOIN v_hoivien_co_ban hv ON hv.MaHV = hd.MaHV
           ${whereClause}
           ORDER BY hd.NgayLap DESC
           LIMIT 50`, params);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: items,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Tạo hóa đơn nháp + tự gắn lô FEFO qua fn_tao_hoa_don_nhap (QT03)
    app.post('/invoices', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = createInvoiceSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Dữ liệu hóa đơn không hợp lệ.',
                },
            });
        }
        const targetCN = request.user.maCN || parsed.data.maCN;
        if (!targetCN) {
            return reply.status(400).send({
                success: false,
                error: { code: 'BRANCH_REQUIRED', message: 'Tài khoản QLT vui lòng chọn chi nhánh lập hóa đơn.' },
            });
        }
        const created = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT o_mahd AS "maHD",
                  o_tong_goc AS "tongHoaDonGoc",
                  o_tong_khuyen_mai AS "tongHoaDonKhuyenMai"
           FROM fn_tao_hoa_don_nhap($1, $2, $3::jsonb, $4)`, [
                targetCN,
                parsed.data.maHV,
                JSON.stringify(parsed.data.items),
                parsed.data.maKM && parsed.data.maKM.length > 0 ? parsed.data.maKM : null,
            ]);
            return res.rows[0];
        });
        return reply.status(201).send({
            success: true,
            data: created,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Xác nhận thanh toán idempotent + trừ kho FEFO + sinh gói + tích điểm nâng hạng qua fn_thanh_toan (QT04)
    app.post('/invoices/:maHD/pay', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'NVBH')] }, async (request, reply) => {
        const start = performance.now();
        const { maHD } = request.params;
        const parsed = payInvoiceSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin thanh toán không hợp lệ.',
                },
            });
        }
        const result = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT o_ketqua AS "ketQua",
                  o_mathanhtoan AS "maThanhToan",
                  o_diemcong AS "diemCong",
                  o_tongdiem AS "tongDiem",
                  o_mahang AS "maHang"
           FROM fn_thanh_toan($1, $2, $3, $4)`, [
                maHD,
                parsed.data.soTien,
                parsed.data.phuongThuc,
                parsed.data.maGiaoDich && parsed.data.maGiaoDich.length > 0 ? parsed.data.maGiaoDich : null,
            ]);
            return res.rows[0];
        });
        return reply.send({
            success: true,
            data: result,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
}
