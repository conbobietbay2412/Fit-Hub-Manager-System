import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withRoleTransaction } from '../../config/db';
import { requireRoles } from '../../middlewares/auth';

const importStockSchema = z.object({
  maCNNhap: z.string().trim().optional(),
  ngayNhap: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày nhập phải theo định dạng YYYY-MM-DD'),
  items: z
    .array(
      z.object({
        MaSP: z.string().trim().min(1, 'Vui lòng chọn sản phẩm'),
        SoLuongNhap: z.coerce.number().int().min(1, 'Số lượng nhập phải >= 1'),
        NgaySanXuat: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày sản xuất không hợp lệ'),
        HanSuDung: z
          .string()
          .regex(/^\d{4}-\d{2}-\d{2}$/)
          .optional()
          .nullable()
          .or(z.literal('')),
      })
    )
    .min(1, 'Phiếu nhập phải có ít nhất 1 lô hàng'),
});

const transferStockSchema = z.object({
  maCNXuat: z.string().trim().optional(),
  maCNNhan: z.string().trim().min(1, 'Vui lòng chọn chi nhánh nhận'),
  ngayDieuChuyen: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Ngày điều chuyển không hợp lệ'),
  items: z
    .array(
      z.object({
        MaLo: z.string().trim().min(1, 'Vui lòng chọn lô hàng'),
        SoLuong: z.coerce.number().int().min(1, 'Số lượng điều chuyển phải >= 1'),
      })
    )
    .min(1, 'Phiếu điều chuyển phải có ít nhất 1 lô'),
});

export async function inventoryRoutes(app: FastifyInstance) {
  // Tồn kho theo lô, danh mục sản phẩm, cảnh báo HSD <= 15 ngày
  app.get(
    '/',
    { preHandler: [requireRoles('QLT', 'QLCN', 'NVBH')] },
    async (request, reply) => {
      const start = performance.now();
      const { maCN, q, onlyActive } = request.query as {
        maCN?: string;
        q?: string;
        onlyActive?: string;
      };
      const effectiveCN = request.user.maCN || maCN || null;

      const data = await withRoleTransaction(request.user.pgRole, async (client) => {
        const conditions: string[] = [];
        const params: unknown[] = [];

        if (effectiveCN) {
          params.push(effectiveCN);
          conditions.push(`MaCN = $${params.length}`);
        }
        if (onlyActive === 'true') {
          conditions.push(`LaLoDangBan = true`);
        }
        if (q && q.trim().length > 0) {
          params.push(`%${q.trim()}%`);
          const idx = params.length;
          conditions.push(`(MaLo ILIKE $${idx} OR MaSP ILIKE $${idx} OR TenSPDV ILIKE $${idx})`);
        }

        const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

        const [stockRes, productsRes, branchesRes] = await Promise.all([
          client.query(
            `SELECT MaCN AS "maCN",
                    MaLo AS "maLo",
                    MaSP AS "maSP",
                    TenSPDV AS "tenSPDV",
                    HanSuDung AS "hanSuDung",
                    SoLuongTon AS "soLuongTon",
                    LaLoDangBan AS "laLoDangBan",
                    CASE
                      WHEN HanSuDung IS NULL THEN 'Không HSD'
                      WHEN HanSuDung < CURRENT_DATE THEN 'Đã hết hạn'
                      WHEN HanSuDung <= CURRENT_DATE + INTERVAL '15 days' THEN 'Sắp hết hạn'
                      ELSE 'Còn hạn'
                    END AS "tinhTrangHsd"
             FROM v_tonkho_chi_nhanh
             ${whereClause}
             ORDER BY LaLoDangBan DESC, HanSuDung ASC NULLS LAST, MaLo
             LIMIT 120`,
            params
          ),
          client.query(
            `SELECT MaSPDV AS "maSPDV",
                    TenSPDV AS "tenSPDV",
                    TenDanhMuc AS "tenDanhMuc",
                    GiaNiemYet AS "giaNiemYet"
             FROM v_sanpham_dichvu
             WHERE Loai = 'SanPham'
             ORDER BY MaSPDV`
          ),
          client.query(
            `SELECT DISTINCT MaCN AS "maCN", TenCN AS "tenCN"
             FROM v_chinhanh_phongtap
             ORDER BY MaCN`
          ),
        ]);

        return {
          stock: stockRes.rows,
          products: productsRes.rows,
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

  // Nhập kho theo lô & cập nhật LoDangBan FEFO qua fn_nhap_kho (QT07)
  app.post(
    '/import',
    { preHandler: [requireRoles('QLT', 'QLCN', 'NVBH')] },
    async (request, reply) => {
      const start = performance.now();
      const parsed = importStockSchema.safeParse(request.body);
      if (!parsed.success) {
        return reply.status(400).send({
          success: false,
          error: {
            code: 'VALIDATION_ERROR',
            message: parsed.error.errors[0]?.message || 'Dữ liệu nhập kho không hợp lệ.',
          },
        });
      }

      const targetCN = request.user.maCN || parsed.data.maCNNhap;
      if (!targetCN) {
        return reply.status(400).send({
          success: false,
          error: { code: 'BRANCH_REQUIRED', message: 'Tài khoản QLT vui lòng chọn chi nhánh nhập kho.' },
        });
      }

      const maPhieu = await withRoleTransaction(request.user.pgRole, async (client) => {
        const res = await client.query<{ maPhieu: string }>(
          `SELECT fn_nhap_kho($1, $2::DATE, $3::jsonb) AS "maPhieu"`,
          [targetCN, parsed.data.ngayNhap, JSON.stringify(parsed.data.items)]
        );
        return res.rows[0]?.maPhieu;
      });

      return reply.status(201).send({
        success: true,
        data: { maPhieu },
        meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
      });
    }
  );

  // Điều chuyển hàng hóa giữa các chi nhánh qua fn_dieu_chuyen_kho (QT08)
  app.post(
    '/transfer',
    { preHandler: [requireRoles('QLT', 'QLCN', 'NVBH')] },
    async (request, reply) => {
      const start = performance.now();
      const parsed = transferStockSchema.safeParse(request.body);
      if (!parsed.success) {
        return reply.status(400).send({
          success: false,
          error: {
            code: 'VALIDATION_ERROR',
            message: parsed.error.errors[0]?.message || 'Dữ liệu điều chuyển không hợp lệ.',
          },
        });
      }

      const sourceCN = request.user.maCN || parsed.data.maCNXuat;
      if (!sourceCN) {
        return reply.status(400).send({
          success: false,
          error: { code: 'BRANCH_REQUIRED', message: 'Tài khoản QLT vui lòng chọn chi nhánh xuất.' },
        });
      }

      const maPhieuDieuChuyen = await withRoleTransaction(request.user.pgRole, async (client) => {
        const res = await client.query<{ maPhieuDieuChuyen: string }>(
          `SELECT fn_dieu_chuyen_kho($1, $2, $3, $4::DATE, $5::jsonb) AS "maPhieuDieuChuyen"`,
          [
            sourceCN,
            parsed.data.maCNNhan,
            request.user.maNV,
            parsed.data.ngayDieuChuyen,
            JSON.stringify(parsed.data.items),
          ]
        );
        return res.rows[0]?.maPhieuDieuChuyen;
      });

      return reply.status(201).send({
        success: true,
        data: { maPhieuDieuChuyen },
        meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
      });
    }
  );
}
