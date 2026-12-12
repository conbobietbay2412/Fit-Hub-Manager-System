import { useQuery } from '@tanstack/react-query';
import { Database, Dumbbell, KeyRound, ShieldCheck } from 'lucide-react';
import React, { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { apiClient } from '../api/client';
import { useAuth } from '../stores/auth-context';
import { ApiSuccess, AuthUser, DemoAccount } from '../types/auth';

const FALLBACK_DEMO: DemoAccount[] = [
  { tenDangNhap: 'tk_qlt_nv001', maNV: 'NV001', tenNV: 'Quản lý tổng', maVaiTro: 'QLT', roleGroup: 'QLT', maCN: null },
  { tenDangNhap: 'tk_qlcn_cn01', maNV: 'NV004', tenNV: 'Quản lý CN01', maVaiTro: 'QLCN', roleGroup: 'QLCN', maCN: 'CN01' },
  { tenDangNhap: 'tk_qlcn_cn02', maNV: 'NV005', tenNV: 'Quản lý CN02', maVaiTro: 'QLCN', roleGroup: 'QLCN', maCN: 'CN02' },
  { tenDangNhap: 'tk_letan_cn01', maNV: 'NV208', tenNV: 'Lễ tân CN01', maVaiTro: 'LETAN', roleGroup: 'LETAN', maCN: 'CN01' },
  { tenDangNhap: 'tk_hlv_nv016', maNV: 'NV016', tenNV: 'HLV PT NV016', maVaiTro: 'GYM', roleGroup: 'HLV', maCN: 'CN01' },
  { tenDangNhap: 'tk_nvbh_cn01', maNV: 'NV244', tenNV: 'NV Bán hàng CN01', maVaiTro: 'NVBH', roleGroup: 'NVBH', maCN: 'CN01' },
];

export function LoginPage() {
  const { login } = useAuth();
  const navigate = useNavigate();

  const [identifier, setIdentifier] = useState('tk_qlt_nv001');
  const [password, setPassword] = useState('123456');
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  const healthQuery = useQuery({
    queryKey: ['health'],
    queryFn: async () => {
      const res = await apiClient.get<
        ApiSuccess<{ status: string; tables: number; materializedViews: number; securityViews: number }>
      >('/health');
      return res.data.data;
    },
    retry: false,
  });

  const demoQuery = useQuery({
    queryKey: ['demo-accounts'],
    queryFn: async () => {
      const res = await apiClient.get<ApiSuccess<DemoAccount[]>>('/auth/demo-accounts');
      return res.data.data;
    },
    retry: false,
  });

  const accounts = demoQuery.data && demoQuery.data.length > 0 ? demoQuery.data : FALLBACK_DEMO;

  const performLogin = async (id: string, pass: string) => {
    setErrorMsg(null);
    setSubmitting(true);
    try {
      const res = await apiClient.post<ApiSuccess<{ token: string; user: AuthUser }>>('/auth/login', {
        identifier: id,
        password: pass,
      });
      login(res.data.data.token, res.data.data.user);
      navigate('/dashboard');
    } catch (err: unknown) {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setErrorMsg(axiosErr.response?.data?.error?.message || 'Đăng nhập thất bại. Vui lòng kiểm tra kết nối Backend/PostgreSQL.');
    } finally {
      setSubmitting(false);
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void performLogin(identifier, password);
  };

  return (
    <div className="flex min-h-screen items-center justify-center bg-slate-100 p-4">
      <div className="grid w-full max-w-4xl gap-6 md:grid-cols-2">
        {/* Left: Login Form */}
        <div className="rounded-2xl border border-slate-200 bg-white p-8 shadow-sm">
          <div className="mb-6 flex items-center gap-3">
            <div className="flex h-11 w-11 items-center justify-center rounded-xl bg-indigo-600 text-white">
              <Dumbbell className="h-6 w-6" />
            </div>
            <div>
              <h1 className="text-xl font-bold text-slate-900">FitLife Hub</h1>
              <p className="text-xs text-slate-500">Hệ thống Quản lý Chuỗi Phòng Gym</p>
            </div>
          </div>

          <div className="mb-5 flex items-center gap-2 rounded-lg border border-slate-200 bg-slate-50 px-3 py-2 text-xs">
            <Database className={`h-4 w-4 ${healthQuery.isSuccess ? 'text-emerald-600' : 'text-amber-500'}`} />
            {healthQuery.isSuccess ? (
              <span className="text-slate-700">
                PostgreSQL 16 sẵn sàng ({healthQuery.data.tables} bảng, {healthQuery.data.materializedViews} MV,{' '}
                {healthQuery.data.securityViews} View)
              </span>
            ) : (
              <span className="text-amber-700">Đang kiểm tra kết nối Backend / PostgreSQL...</span>
            )}
          </div>

          <form onSubmit={handleSubmit} className="space-y-4">
            <div>
              <label className="mb-1 block text-xs font-semibold uppercase tracking-wide text-slate-600">
                Tài khoản / Mã NV / SĐT
              </label>
              <input
                type="text"
                value={identifier}
                onChange={(e) => setIdentifier(e.target.value)}
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                placeholder="VD: tk_qlt_nv001 hoặc NV001"
                required
              />
            </div>

            <div>
              <label className="mb-1 block text-xs font-semibold uppercase tracking-wide text-slate-600">
                Mật khẩu
              </label>
              <input
                type="password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                required
              />
            </div>

            {errorMsg && (
              <div className="rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-xs text-red-700">
                {errorMsg}
              </div>
            )}

            <button
              type="submit"
              disabled={submitting}
              className="flex w-full items-center justify-center gap-2 rounded-lg bg-indigo-600 px-4 py-2.5 text-sm font-semibold text-white hover:bg-indigo-700 disabled:opacity-50"
            >
              <KeyRound className="h-4 w-4" />
              {submitting ? 'Đang xác thực...' : 'Đăng nhập'}
            </button>
          </form>
        </div>

        {/* Right: 6 Demo Accounts */}
        <div className="rounded-2xl border border-slate-200 bg-white p-8 shadow-sm">
          <div className="mb-4 flex items-center gap-2">
            <ShieldCheck className="h-5 w-5 text-indigo-600" />
            <h2 className="text-base font-bold text-slate-900">6 Tài khoản Mẫu theo Role PostgreSQL</h2>
          </div>
          <p className="mb-4 text-xs text-slate-500">
            Bấm chọn nhanh để đăng nhập và kiểm thử phân quyền dữ liệu theo <code className="font-mono">SET LOCAL ROLE</code> (mật khẩu mặc định: <code className="font-mono">123456</code>).
          </p>

          <div className="space-y-2.5">
            {accounts.map((acc) => (
              <button
                key={acc.tenDangNhap}
                type="button"
                disabled={submitting}
                onClick={() => {
                  setIdentifier(acc.tenDangNhap);
                  setPassword('123456');
                  void performLogin(acc.tenDangNhap, '123456');
                }}
                className="flex w-full items-center justify-between rounded-xl border border-slate-200 px-3.5 py-2.5 text-left transition-colors hover:border-indigo-300 hover:bg-indigo-50/50"
              >
                <div>
                  <div className="text-sm font-semibold text-slate-900">{acc.tenNV}</div>
                  <div className="font-mono text-xs text-slate-500">
                    {acc.tenDangNhap} · {acc.maNV}
                  </div>
                </div>
                <div className="text-right">
                  <span className="inline-block rounded bg-slate-100 px-2 py-0.5 text-xs font-semibold text-slate-700">
                    {acc.roleGroup}
                  </span>
                  <div className="mt-0.5 text-[11px] text-slate-400">
                    {acc.maCN || 'Toàn chuỗi'}
                  </div>
                </div>
              </button>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}
