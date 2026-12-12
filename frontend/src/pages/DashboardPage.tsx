import { useQuery } from '@tanstack/react-query';
import { CheckCircle2, Shield } from 'lucide-react';
import { apiClient } from '../api/client';
import { useAuth } from '../stores/auth-context';
import { ApiSuccess, AuthUser } from '../types/auth';

export function DashboardPage() {
  const { user } = useAuth();

  const meQuery = useQuery({
    queryKey: ['auth-me'],
    queryFn: async () => {
      const res = await apiClient.get<
        ApiSuccess<{
          jwt: AuthUser;
          dbSession: { manv: string; tennv: string; mavaitro: string; macn: string | null } | null;
        }>
      >('/auth/me');
      return res.data;
    },
  });

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold text-slate-900">Tổng quan Điều hành</h1>
        <p className="mt-1 text-sm text-slate-500">
          Giai đoạn 1 — Xác thực JWT &amp; Cô lập dữ liệu qua PostgreSQL Role (<code className="font-mono">{user?.pgRole}</code>)
        </p>
      </div>

      <div className="grid gap-4 md:grid-cols-2">
        <div className="rounded-xl border border-slate-200 bg-white p-5">
          <div className="mb-3 flex items-center gap-2 text-sm font-semibold text-slate-800">
            <Shield className="h-4 w-4 text-indigo-600" />
            Phiên JWT hiện tại
          </div>
          <dl className="space-y-1.5 text-sm">
            <div className="flex justify-between">
              <dt className="text-slate-500">Nhân viên:</dt>
              <dd className="font-medium text-slate-900">{user?.tenNV} ({user?.maNV})</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-slate-500">Nhóm vai trò:</dt>
              <dd className="font-semibold text-indigo-700">{user?.roleGroup}</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-slate-500">Phạm vi chi nhánh:</dt>
              <dd className="font-medium text-slate-900">{user?.maCN || 'Toàn hệ thống (12 CN)'}</dd>
            </div>
          </dl>
        </div>

        <div className="rounded-xl border border-slate-200 bg-white p-5">
          <div className="mb-3 flex items-center gap-2 text-sm font-semibold text-slate-800">
            <CheckCircle2 className="h-4 w-4 text-emerald-600" />
            Xác thực từ PostgreSQL <code className="font-mono text-xs">v_phien_nhan_vien</code>
          </div>
          {meQuery.isLoading ? (
            <p className="text-sm text-slate-400">Đang truy vấn PostgreSQL với SET LOCAL ROLE...</p>
          ) : meQuery.isError ? (
            <p className="text-sm text-red-600">Không thể truy vấn phiên CSDL.</p>
          ) : (
            <dl className="space-y-1.5 text-sm">
              <div className="flex justify-between">
                <dt className="text-slate-500">DB MaNV:</dt>
                <dd className="font-mono font-medium text-slate-900">{meQuery.data?.data.dbSession?.manv ?? '—'}</dd>
              </div>
              <div className="flex justify-between">
                <dt className="text-slate-500">DB MaVaiTro:</dt>
                <dd className="font-mono font-medium text-slate-900">{meQuery.data?.data.dbSession?.mavaitro ?? '—'}</dd>
              </div>
              <div className="flex justify-between">
                <dt className="text-slate-500">Thời gian truy vấn:</dt>
                <dd className="font-mono text-emerald-700">{meQuery.data?.meta?.executionTimeMs ?? 0} ms</dd>
              </div>
            </dl>
          )}
        </div>
      </div>
    </div>
  );
}
