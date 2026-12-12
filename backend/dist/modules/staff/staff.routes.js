"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.staffRoutes = staffRoutes;
const zod_1 = require("zod");
const db_1 = require("../../config/db");
const auth_1 = require("../../middlewares/auth");
const transferStaffSchema = zod_1.z.object({
    maNV: zod_1.z.string().trim().min(1, 'Vui lòng chọn nhân viên'),
    maCNMoi: zod_1.z.string().trim().min(1, 'Vui lòng chọn chi nhánh mới'),
    ngayHieuLuc: zod_1.z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày hiệu lực phải theo định dạng YYYY-MM-DD'),
});
const closeCommissionSchema = zod_1.z.object({
    thang: zod_1.z.coerce.number().int().min(1).max(12),
    nam: zod_1.z.coerce.number().int().min(2020).max(2100),
});
const ratingSchema = zod_1.z.object({
    maHV: zod_1.z.string().trim().min(1, 'Vui lòng nhập Mã HV'),
    maHLV: zod_1.z.string().trim().min(1, 'Vui lòng nhập Mã HLV'),
    diemDanhGia: zod_1.z.coerce.number().int().min(1).max(5),
    nhanXet: zod_1.z.string().trim().optional().nullable(),
    maLichHen: zod_1.z.string().trim().optional().nullable(),
    maBuoiHoc: zod_1.z.string().trim().optional().nullable(),
});
async function staffRoutes(app) {
    // Tổng hợp Nhân sự, Phân công, Hoa hồng & Đánh giá theo đúng 5 role
    app.get('/', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'HLV')] }, async (request, reply) => {
        const start = performance.now();
        const { maCN, thang, nam } = request.query;
        const data = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            if (request.user.roleGroup === 'HLV') {
                const [sessionsRes, ratingsRes] = await Promise.all([
                    client.query(`SELECT MaBuoiHoc AS "maBuoiHoc",
                      MaLopHoc AS "maLopHoc",
                      TenLop AS "tenLop",
                      MaPhong AS "maPhong",
                      NgayHoc AS "ngayHoc",
                      GioBatDau AS "gioBatDau",
                      GioKetThuc AS "gioKetThuc",
                      TrangThai AS "trangThai"
               FROM v_hlv_buoi_day_cua_toi
               ORDER BY NgayHoc DESC, GioBatDau DESC
               LIMIT 40`),
                    client.query(`SELECT MaDanhGia AS "maDanhGia",
                      MaLichHen AS "maLichHen",
                      MaBuoiHoc AS "maBuoiHoc",
                      DiemDanhGia AS "diemDanhGia",
                      NhanXet AS "nhanXet",
                      ThoiGianDanhGia AS "thoiGianDanhGia"
               FROM v_hlv_danh_gia_cua_toi
               ORDER BY ThoiGianDanhGia DESC
               LIMIT 40`),
                ]);
                return {
                    staff: [],
                    assignments: [],
                    commissions: [],
                    mySessions: sessionsRes.rows,
                    myRatings: ratingsRes.rows,
                    branches: [],
                };
            }
            const effectiveCN = request.user.maCN || maCN || null;
            const staffView = request.user.roleGroup === 'QLT' ? 'v_nhanvien_luong_toan_chuoi' : 'v_nhanvien_chi_nhanh';
            const salaryCol = request.user.roleGroup === 'QLT' ? 'LuongCoBan AS "luongCoBan",' : '';
            const staffParams = effectiveCN ? [effectiveCN] : [];
            const staffWhere = effectiveCN ? 'WHERE MaCN = $1' : '';
            const hhConditions = [];
            const hhParams = [];
            if (effectiveCN) {
                hhParams.push(effectiveCN);
                hhConditions.push(`MaCN = $${hhParams.length}`);
            }
            if (thang && Number(thang) > 0) {
                hhParams.push(Number(thang));
                hhConditions.push(`Thang = $${hhParams.length}`);
            }
            if (nam && Number(nam) > 0) {
                hhParams.push(Number(nam));
                hhConditions.push(`Nam = $${hhParams.length}`);
            }
            const hhWhere = hhConditions.length > 0 ? `WHERE ${hhConditions.join(' AND ')}` : '';
            const [staffRes, assignRes, commRes, branchRes] = await Promise.all([
                client.query(`SELECT MaNV AS "maNV",
                    TenNV AS "tenNV",
                    MaVaiTro AS "maVaiTro",
                    MaCN AS "maCN",
                    SoDienThoai AS "soDienThoai",
                    TrangThai AS "trangThai",
                    ${salaryCol}
                    MucHoaHongBuoi AS "mucHoaHongBuoi"
             FROM ${staffView}
             ${staffWhere}
             ORDER BY MaNV
             LIMIT 100`, staffParams),
                client.query(`SELECT MaPhanCong AS "maPhanCong",
                    MaNV AS "maNV",
                    TenNV AS "tenNV",
                    MaCN AS "maCN",
                    NgayBatDau AS "ngayBatDau",
                    NgayKetThuc AS "ngayKetThuc",
                    ThoiDiemGhiNhan AS "thoiDiemGhiNhan"
             FROM v_phancong_chi_nhanh
             ${staffWhere}
             ORDER BY NgayBatDau DESC, MaPhanCong DESC
             LIMIT 60`, staffParams),
                client.query(`SELECT MaBangHH AS "maBangHH",
                    MaHLV AS "maHLV",
                    TenHLV AS "tenHLV",
                    MaCN AS "maCN",
                    Thang AS "thang",
                    Nam AS "nam",
                    SoBuoiHoanThanh AS "soBuoiHoanThanh",
                    TongHoaHong AS "tongHoaHong",
                    NgayChot AS "ngayChot"
             FROM v_hoahong_chi_nhanh
             ${hhWhere}
             ORDER BY Nam DESC, Thang DESC, TongHoaHong DESC
             LIMIT 60`, hhParams),
                client.query(`SELECT DISTINCT MaCN AS "maCN", TenCN AS "tenCN"
             FROM v_chinhanh_phongtap
             ORDER BY MaCN`),
            ]);
            return {
                staff: staffRes.rows,
                assignments: assignRes.rows,
                commissions: commRes.rows,
                mySessions: [],
                myRatings: [],
                branches: branchRes.rows,
            };
        });
        return reply.send({
            success: true,
            data,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Điều chuyển nhân sự giữa chi nhánh qua fn_dieu_chuyen_nhan_su (chỉ QLT)
    app.post('/transfer', { preHandler: [(0, auth_1.requireRoles)('QLT')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = transferStaffSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin điều chuyển nhân sự không hợp lệ.',
                },
            });
        }
        const maPhanCong = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT fn_dieu_chuyen_nhan_su($1, $2, $3::DATE) AS "maPhanCong"`, [parsed.data.maNV, parsed.data.maCNMoi, parsed.data.ngayHieuLuc]);
            return res.rows[0]?.maPhanCong;
        });
        return reply.status(201).send({
            success: true,
            data: { maPhanCong },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Chốt bảng hoa hồng tháng qua fn_chot_hoa_hong (chỉ QLT)
    app.post('/commissions/close', { preHandler: [(0, auth_1.requireRoles)('QLT')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = closeCommissionSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Kỳ chốt hoa hồng không hợp lệ.',
                },
            });
        }
        const rows = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT o_mahlv AS "maHLV",
                  o_macn AS "maCN",
                  o_sobuoi AS "soBuoiHoanThanh",
                  o_tonghoahong AS "tongHoaHong"
           FROM fn_chot_hoa_hong($1, $2)`, [parsed.data.thang, parsed.data.nam]);
            return res.rows;
        });
        return reply.send({
            success: true,
            data: rows,
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
    // Ghi nhận đánh giá HLV qua fn_danh_gia_hlv (QLT, QLCN, LETAN)
    app.post('/ratings', { preHandler: [(0, auth_1.requireRoles)('QLT', 'QLCN', 'LETAN')] }, async (request, reply) => {
        const start = performance.now();
        const parsed = ratingSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.status(400).send({
                success: false,
                error: {
                    code: 'VALIDATION_ERROR',
                    message: parsed.error.errors[0]?.message || 'Thông tin đánh giá không hợp lệ.',
                },
            });
        }
        const d = parsed.data;
        const maDanhGia = await (0, db_1.withRoleTransaction)(request.user.pgRole, async (client) => {
            const res = await client.query(`SELECT fn_danh_gia_hlv($1, $2, $3, $4, $5, $6) AS "maDanhGia"`, [
                d.maHV,
                d.maHLV,
                d.diemDanhGia,
                d.nhanXet || null,
                d.maLichHen || null,
                d.maBuoiHoc || null,
            ]);
            return res.rows[0]?.maDanhGia;
        });
        return reply.status(201).send({
            success: true,
            data: { maDanhGia },
            meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
        });
    });
}
