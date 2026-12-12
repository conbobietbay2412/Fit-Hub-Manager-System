import { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { withRoleTransaction, withSystemClient } from '../../config/db';
import { authenticate } from '../../middlewares/auth';
import { JwtUserPayload, mapVaiTroToRoleGroup } from '../../types/auth';

const loginSchema = z.object({
  identifier: z.string().trim().min(1, 'Vui lòng nhập tài khoản, mã NV hoặc SĐT'),
  password: z.string().min(1, 'Vui lòng nhập mật khẩu'),
});

export async function authRoutes(app: FastifyInstance) {
  // Danh sách 6 tài khoản mẫu đã ánh xạ trong TaiKhoanNhanVien (14_t3_views_and_roles.sql)
  app.get('/demo-accounts', async (_request, reply) => {
    const start = performance.now();
    const rows = await withSystemClient(async (client) => {
      const res = await client.query<{
        tendangnhap: string;
        manv: string;
        tennv: string;
        mavaitro: string;
        macn: string | null;
      }>(`
        SELECT tk.TenDangNhap AS tendangnhap,
               tk.MaNV        AS manv,
               nv.TenNV       AS tennv,
               nv.MaVaiTro    AS mavaitro,
               nv.MaCN        AS macn
        FROM TaiKhoanNhanVien tk
        JOIN NhanVien nv ON nv.MaNV = tk.MaNV
        WHERE nv.TrangThai = 'Đang làm'
        ORDER BY tk.TenDangNhap
      `);
      return res.rows;
    });

    return reply.send({
      success: true,
      data: rows.map((r) => ({
        tenDangNhap: r.tendangnhap,
        maNV: r.manv,
        tenNV: r.tennv,
        maVaiTro: r.mavaitro,
        roleGroup: mapVaiTroToRoleGroup(r.mavaitro),
        maCN: r.macn,
      })),
      meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
    });
  });

  // Đăng nhập bằng TenDangNhap (tk_*), MaNV hoặc SoDienThoai
  app.post('/login', async (request, reply) => {
    const start = performance.now();
    const parsed = loginSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.status(400).send({
        success: false,
        error: {
          code: 'VALIDATION_ERROR',
          message: parsed.error.errors[0]?.message || 'Dữ liệu đăng nhập không hợp lệ.',
        },
      });
    }

    const { identifier, password } = parsed.data;
    if (password !== '123456') {
      return reply.status(401).send({
        success: false,
        error: {
          code: 'INVALID_CREDENTIALS',
          message: 'Mật khẩu không chính xác (mật khẩu tài khoản mẫu: 123456).',
        },
      });
    }

    const userRow = await withSystemClient(async (client) => {
      const res = await client.query<{
        tendangnhap: string;
        manv: string;
        tennv: string;
        mavaitro: string;
        macn: string | null;
        trangthai: string;
      }>(
        `
        SELECT tk.TenDangNhap AS tendangnhap,
               nv.MaNV        AS manv,
               nv.TenNV       AS tennv,
               nv.MaVaiTro    AS mavaitro,
               nv.MaCN        AS macn,
               nv.TrangThai   AS trangthai
        FROM NhanVien nv
        LEFT JOIN TaiKhoanNhanVien tk ON tk.MaNV = nv.MaNV
        WHERE tk.TenDangNhap = $1 OR nv.MaNV = $1 OR nv.SoDienThoai = $1
        LIMIT 1
        `,
        [identifier]
      );
      return res.rows[0];
    });

    if (!userRow) {
      return reply.status(401).send({
        success: false,
        error: {
          code: 'USER_NOT_FOUND',
          message: 'Không tìm thấy nhân viên hoặc tài khoản tương ứng.',
        },
      });
    }

    if (userRow.trangthai !== 'Đang làm') {
      return reply.status(403).send({
        success: false,
        error: {
          code: 'INACTIVE_STAFF',
          message: `Nhân viên ${userRow.manv} đã nghỉ việc.`,
        },
      });
    }

    if (!userRow.tendangnhap) {
      return reply.status(403).send({
        success: false,
        error: {
          code: 'UNMAPPED_PG_ROLE',
          message: `Nhân viên ${userRow.manv} chưa được ánh xạ tài khoản PostgreSQL trong TaiKhoanNhanVien.`,
        },
      });
    }

    const payload: JwtUserPayload = {
      maNV: userRow.manv,
      tenNV: userRow.tennv,
      maVaiTro: userRow.mavaitro,
      roleGroup: mapVaiTroToRoleGroup(userRow.mavaitro),
      maCN: userRow.macn,
      pgRole: userRow.tendangnhap,
    };

    const token = app.jwt.sign(payload, { expiresIn: '12h' });

    return reply.send({
      success: true,
      data: {
        token,
        user: payload,
      },
      meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
    });
  });

  // Kiểm tra phiên hiện tại thông qua View bảo mật v_phien_nhan_vien với SET LOCAL ROLE
  app.get('/me', { preHandler: [authenticate] }, async (request, reply) => {
    const start = performance.now();
    const sessionRow = await withRoleTransaction(request.user.pgRole, async (client) => {
      const res = await client.query<{
        manv: string;
        tennv: string;
        mavaitro: string;
        macn: string | null;
      }>('SELECT MaNV AS manv, TenNV AS tennv, MaVaiTro AS mavaitro, MaCN AS macn FROM v_phien_nhan_vien');
      return res.rows[0];
    });

    return reply.send({
      success: true,
      data: {
        jwt: request.user,
        dbSession: sessionRow || null,
      },
      meta: { executionTimeMs: Number((performance.now() - start).toFixed(2)) },
    });
  });
}
