import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withRoleTransaction } from '../../config/db';
import { requireRoles } from '../../middlewares/auth';

const refreshSchema = z.object({
  mv: z.enum(['kb5', 'kb6', 'kb7', 'kb8']).optional().nullable(),
});

export async function reportsRoutes(app: FastifyInstance) {
  // Tổng hợp báo cáo OLAP từ 4 Materialized Views (v_bc_kb5..kb8) + Churn KB9 + Lớp học KB10
  app.get(
    '/overview',
    { preHandler: [requireRoles('QLT', 'QLCN')] },
    async (request, reply) => {
      const start = performance.now();
      const { maCN, from, to } = request.query as {
        maCN?: string;
        from?: string;
        to?: string;
      };
      const effectiveCN = request.user.maCN || maCN || null;

      const data = await withRoleTransaction(request.user.pgRole, async (client) => {
        const cnCond = effectiveCN ? 'AND MaCN = $3' : '';
        const dateParams: unknown[] = [from || '2025-01-01', to || '2026-12-31'];
        if (effectiveCN) dateParams.push(effectiveCN);

        const [
          kpiRes,
          revenueByBranchRes,
          revenueByMonthRes,
          hourlyTrafficRes,
          topProductsRes,
          ptCommissionRes,
          churnRes,
          classCapacityRes,
          branchesRes,
        ] = await Promise.all([
          client.query(
            `SELECT COALESCE(SUM(SoHoaDon), 0)::BIGINT AS "tongHoaDon",
                    COALESCE(SUM(TongGoc), 0)::NUMERIC AS "tongGoc",
                    COALESCE(SUM(TongGiamGia), 0)::NUMERIC AS "tongGiamGia",
                    COALESCE(SUM(DoanhThuThucThu), 0)::NUMERIC AS "doanhThuThucThu"
             FROM v_bc_kb6_doanhthu_ngay_cn
             WHERE Ngay BETWEEN $1::DATE AND $2::DATE ${cnCond}`,
            dateParams
          ),
          client.query(
            `SELECT MaCN AS "maCN",
                    SUM(SoHoaDon)::BIGINT AS "soHoaDon",
                    SUM(TongGoc)::NUMERIC AS "tongGoc",
                    SUM(TongGiamGia)::NUMERIC AS "tongGiamGia",
                    SUM(DoanhThuThucThu)::NUMERIC AS "doanhThuThucThu"
             FROM v_bc_kb6_doanhthu_ngay_cn
             WHERE Ngay BETWEEN $1::DATE AND $2::DATE ${cnCond}
             GROUP BY MaCN
             ORDER BY "doanhThuThucThu" DESC`,
            dateParams
          ),
          client.query(
            `SELECT TO_CHAR(DATE_TRUNC('month', Ngay), 'YYYY-MM') AS "thang",
                    SUM(TongGoc)::NUMERIC AS "tongGoc",
                    SUM(DoanhThuThucThu)::NUMERIC AS "doanhThuThucThu"
             FROM v_bc_kb6_doanhthu_ngay_cn
             WHERE Ngay BETWEEN $1::DATE AND $2::DATE ${cnCond}
             GROUP BY 1
             ORDER BY 1`,
            dateParams
          ),
          client.query(
            `SELECT KhungGio AS "khungGio",
                    SUM(SoLuot)::BIGINT AS "soLuot"
             FROM v_bc_kb5_checkin_gio_cn
             WHERE Ngay BETWEEN $1::DATE AND $2::DATE ${cnCond}
             GROUP BY KhungGio
             ORDER BY KhungGio`,
            dateParams
          ),
          client.query(
            `SELECT b.MaSPDV AS "maSPDV",
                    sp.TenSPDV AS "tenSPDV",
                    sp.Loai AS "loai",
                    SUM(b.TongSoLuong)::BIGINT AS "tongSoLuong",
                    SUM(b.TongDoanhThuGoc)::NUMERIC AS "tongDoanhThuGoc",
                    SUM(b.SoHoaDon)::BIGINT AS "soHoaDon"
             FROM v_bc_kb7_banhang_ngay_cn_spdv b
             JOIN v_sanpham_dichvu sp ON sp.MaSPDV = b.MaSPDV
             WHERE b.Ngay BETWEEN $1::DATE AND $2::DATE ${effectiveCN ? 'AND b.MaCN = $3' : ''}
             GROUP BY b.MaSPDV, sp.TenSPDV, sp.Loai
             ORDER BY "tongDoanhThuGoc" DESC
             LIMIT 15`,
            dateParams
          ),
          client.query(
            `SELECT TO_CHAR(Thang, 'YYYY-MM') AS "thang",
                    MaCN AS "maCN",
                    MaPT AS "maPT",
                    SoBuoiHoanThanh AS "soBuoiHoanThanh",
                    TongDiemDanhGia AS "tongDiemDanhGia",
                    SoLuotDanhGia AS "soLuotDanhGia",
                    CASE WHEN SoLuotDanhGia > 0
                         THEN ROUND(TongDiemDanhGia::NUMERIC / SoLuotDanhGia, 2)
                         ELSE NULL END AS "diemTrungBinh"
             FROM v_bc_kb8_hoahong_thang_cn_pt
             WHERE Thang BETWEEN DATE_TRUNC('month', $1::DATE) AND DATE_TRUNC('month', $2::DATE)
               ${cnCond}
             ORDER BY Thang DESC, SoBuoiHoanThanh DESC
             LIMIT 30`,
            dateParams
          ),
          client.query(
            `SELECT MaHV AS "maHV",
                    TenHV AS "tenHV",
                    SoDienThoai AS "soDienThoai",
                    TenHang AS "tenHang",
                    LanCheckInCuoi AS "lanCheckInCuoi",
                    MaGoiDaMua AS "maGoiDaMua",
                    TenSPDV AS "tenSPDV",
                    NgayHetHan AS "ngayHetHan",
                    SoBuoiConLai AS "soBuoiConLai",
                    SoNgayConLai AS "soNgayConLai",
                    SoNgayChuaTap AS "soNgayChuaTap"
             FROM v_churn_canh_bao
             ORDER BY NgayHetHan ASC NULLS LAST, LanCheckInCuoi ASC NULLS LAST
             LIMIT 30`
          ),
          client.query(
            `SELECT MaLopHoc AS "maLopHoc",
                    TenLop AS "tenLop",
                    MaCN AS "maCN",
                    SoLuongDaDangKy AS "soLuongDaDangKy",
                    SoLuongToiDa AS "soLuongToiDa",
                    ROUND((SoLuongDaDangKy::NUMERIC / NULLIF(SoLuongToiDa, 0)) * 100, 1) AS "tyLeLapDay"
             FROM v_lop_hoc_chi_nhanh
             ${effectiveCN ? 'WHERE MaCN = $1' : ''}
             ORDER BY "tyLeLapDay" DESC NULLS LAST
             LIMIT 20`,
            effectiveCN ? [effectiveCN] : []
          ),
          client.query(
            `SELECT DISTINCT MaCN AS "maCN", TenCN AS "tenCN"
             FROM v_chinhanh_phongtap
             ORDER BY MaCN`
          ),
        ]);

        return {
          kpi: kpiRes.rows[0],
          revenueByBranch: revenueByBranchRes.rows,
          revenueByMonth: revenueByMonthRes.rows,
          hourlyTraffic: hourlyTrafficRes.rows,
          topProducts: topProductsRes.rows,
          ptCommissions: ptCommissionRes.rows,
          churnAlerts: churnRes.rows,
          classCapacity: classCapacityRes.rows,
          branches: branchesRes.rows,
        };
      });

      return reply.send({
        success: true,
        data,
        meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
      });
    }
  );

  // Làm mới Materialized Views không khóa đọc (CONCURRENTLY) qua fn_refresh_mv_bao_cao
  app.post(
    '/refresh',
    { preHandler: [requireRoles('QLT', 'QLCN')] },
    async (request, reply) => {
      const start = performance.now();
      const parsed = refreshSchema.safeParse(request.body || {});
      if (!parsed.success) {
        return reply.status(400).send({
          success: false,
          error: { code: 'VALIDATION_ERROR', message: 'Tham số làm mới MV không hợp lệ.' },
        });
      }

      const refreshed = await withRoleTransaction(request.user.pgRole, async (client) => {
        const res = await client.query(
          `SELECT o_mv AS "mv",
                  o_so_dong AS "soDong",
                  o_thoi_gian_ms AS "thoiGianMs"
           FROM fn_refresh_mv_bao_cao($1)`,
          [parsed.data.mv || null]
        );
        return res.rows;
      });

      return reply.send({
        success: true,
        data: refreshed,
        meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
      });
    }
  );
}
