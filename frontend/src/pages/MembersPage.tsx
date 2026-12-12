import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Award,
  Calendar,
  CheckCircle2,
  Clock,
  CreditCard,
  Plus,
  Search,
  UserPlus,
  X,
} from 'lucide-react';
import React, { useState } from 'react';
import {
  activateMemberPackage,
  fetchMemberDetail,
  fetchMembers,
  registerMember,
  RegisterMemberPayload,
} from '../api/members';

const RANK_BADGE: Record<string, string> = {
  H01: 'bg-amber-50 text-amber-800 border-amber-200',
  H02: 'bg-slate-100 text-slate-700 border-slate-300',
  H03: 'bg-yellow-50 text-yellow-800 border-yellow-300',
  H04: 'bg-cyan-50 text-cyan-800 border-cyan-300',
};

const PKG_BADGE: Record<string, string> = {
  'Đang dùng': 'bg-emerald-50 text-emerald-700 border-emerald-200',
  'Chưa kích hoạt': 'bg-amber-50 text-amber-700 border-amber-200',
  'Hết hạn': 'bg-red-50 text-red-700 border-red-200',
  'Đã dùng hết': 'bg-slate-100 text-slate-600 border-slate-200',
};

function formatDateTime(value: string | null | undefined) {
  if (!value) return 'Chưa có';
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return value;
  return d.toLocaleString('vi-VN');
}

function formatDate(value: string | null | undefined) {
  if (!value) return '—';
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return value;
  return d.toLocaleDateString('vi-VN');
}

export function MembersPage() {
  const queryClient = useQueryClient();
  const [searchInput, setSearchInput] = useState('');
  const [searchQuery, setSearchQuery] = useState('');
  const [rankFilter, setRankFilter] = useState('');
  const [page, setPage] = useState(1);
  const [selectedMaHV, setSelectedMaHV] = useState<string | null>(null);
  const [showRegisterModal, setShowRegisterModal] = useState(false);

  const [form, setForm] = useState<RegisterMemberPayload>({
    tenHV: '',
    soDienThoai: '',
    cccd: '',
    gioiTinh: 'Nam',
    email: '',
    ngaySinh: '',
  });
  const [formError, setFormError] = useState<string | null>(null);
  const [bannerMsg, setBannerMsg] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  const membersQuery = useQuery({
    queryKey: ['members', searchQuery, rankFilter, page],
    queryFn: () => fetchMembers({ q: searchQuery || undefined, hang: rankFilter || undefined, page, limit: 15 }),
  });

  const detailQuery = useQuery({
    queryKey: ['member-detail', selectedMaHV],
    queryFn: () => fetchMemberDetail(selectedMaHV!),
    enabled: Boolean(selectedMaHV),
  });

  const registerMutation = useMutation({
    mutationFn: registerMember,
    onSuccess: (res) => {
      setShowRegisterModal(false);
      setForm({ tenHV: '', soDienThoai: '', cccd: '', gioiTinh: 'Nam', email: '', ngaySinh: '' });
      setFormError(null);
      setBannerMsg({
        type: 'success',
        text: `Đã đăng ký hội viên ${res.data.tenHV} (${res.data.maHV}) — Hạng mặc định H01.`,
      });
      setSelectedMaHV(res.data.maHV);
      void queryClient.invalidateQueries({ queryKey: ['members'] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setFormError(axiosErr.response?.data?.error?.message || 'Đăng ký hội viên thất bại.');
    },
  });

  const activateMutation = useMutation({
    mutationFn: (maGoiDaMua: string) => activateMemberPackage(maGoiDaMua),
    onSuccess: (res) => {
      setBannerMsg({
        type: 'success',
        text: `Đã kích hoạt gói ${res.data.maGoiDaMua} (${formatDate(res.data.ngayKichHoat)} → ${formatDate(res.data.ngayHetHan)}).`,
      });
      void queryClient.invalidateQueries({ queryKey: ['member-detail', selectedMaHV] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setBannerMsg({
        type: 'error',
        text: axiosErr.response?.data?.error?.message || 'Không thể kích hoạt gói.',
      });
    },
  });

  const handleSearchSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    setPage(1);
    setSearchQuery(searchInput.trim());
  };

  const handleRegisterSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    setFormError(null);
    registerMutation.mutate(form);
  };

  const total = membersQuery.data?.data.total ?? 0;
  const totalPages = Math.max(1, Math.ceil(total / 15));

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Quản lý Hội viên &amp; Hạng (QT01)</h1>
          <p className="mt-1 text-xs text-slate-500">
            Dữ liệu đọc từ <code className="font-mono">v_hoivien_co_ban</code> (tự động ẩn CCCD/Email theo chuẩn bảo mật T3) · Cột tối ưu <code className="font-mono">LanCheckInCuoi</code>
          </p>
        </div>
        <button
          type="button"
          onClick={() => {
            setFormError(null);
            setShowRegisterModal(true);
          }}
          className="inline-flex items-center gap-2 rounded-lg bg-indigo-600 px-4 py-2 text-sm font-semibold text-white hover:bg-indigo-700"
        >
          <UserPlus className="h-4 w-4" />
          Đăng ký hội viên mới
        </button>
      </div>

      {bannerMsg && (
        <div
          className={`flex items-center justify-between rounded-lg border px-4 py-2.5 text-sm ${
            bannerMsg.type === 'success'
              ? 'border-emerald-200 bg-emerald-50 text-emerald-800'
              : 'border-red-200 bg-red-50 text-red-800'
          }`}
        >
          <span>{bannerMsg.text}</span>
          <button type="button" onClick={() => setBannerMsg(null)} className="ml-3 text-xs font-semibold underline">
            Đóng
          </button>
        </div>
      )}

      {/* Search & Filter */}
      <form onSubmit={handleSearchSubmit} className="flex flex-wrap items-center gap-3 rounded-xl border border-slate-200 bg-white p-4">
        <div className="relative min-w-[260px] flex-1">
          <Search className="pointer-events-none absolute left-3 top-2.5 h-4 w-4 text-slate-400" />
          <input
            type="text"
            value={searchInput}
            onChange={(e) => setSearchInput(e.target.value)}
            placeholder="Tìm theo Mã HV (HV00001), Họ tên hoặc SĐT..."
            className="w-full rounded-lg border border-slate-300 py-2 pl-9 pr-3 text-sm focus:border-indigo-500 focus:outline-none"
          />
        </div>
        <select
          value={rankFilter}
          onChange={(e) => {
            setRankFilter(e.target.value);
            setPage(1);
          }}
          className="rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
        >
          <option value="">Tất cả hạng</option>
          <option value="H01">H01 - Đồng</option>
          <option value="H02">H02 - Bạc</option>
          <option value="H03">H03 - Vàng</option>
          <option value="H04">H04 - Kim Cương</option>
        </select>
        <button
          type="submit"
          className="rounded-lg bg-slate-900 px-4 py-2 text-sm font-medium text-white hover:bg-slate-800"
        >
          Tìm kiếm
        </button>
        {membersQuery.data?.meta?.executionTimeMs !== undefined && (
          <span className="ml-auto font-mono text-xs text-slate-400">
            {total.toLocaleString('vi-VN')} hội viên · {membersQuery.data.meta.executionTimeMs} ms
          </span>
        )}
      </form>

      {/* Main Split Grid */}
      <div className="grid gap-5 lg:grid-cols-12">
        {/* Table */}
        <div className="overflow-hidden rounded-xl border border-slate-200 bg-white lg:col-span-7">
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                <tr>
                  <th className="px-4 py-3">Hội viên</th>
                  <th className="px-4 py-3">SĐT</th>
                  <th className="px-4 py-3">Hạng / Điểm</th>
                  <th className="px-4 py-3">Check-in cuối</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {membersQuery.isLoading ? (
                  <tr>
                    <td colSpan={4} className="px-4 py-8 text-center text-slate-400">
                      Đang tải danh sách hội viên...
                    </td>
                  </tr>
                ) : membersQuery.data?.data.items.length === 0 ? (
                  <tr>
                    <td colSpan={4} className="px-4 py-8 text-center text-slate-400">
                      Không có hội viên nào khớp điều kiện tìm kiếm.
                    </td>
                  </tr>
                ) : (
                  membersQuery.data?.data.items.map((hv) => (
                    <tr
                      key={hv.maHV}
                      onClick={() => setSelectedMaHV(hv.maHV)}
                      className={`cursor-pointer transition-colors hover:bg-indigo-50/50 ${
                        selectedMaHV === hv.maHV ? 'bg-indigo-50/70' : ''
                      }`}
                    >
                      <td className="px-4 py-3">
                        <div className="font-semibold text-slate-900">{hv.tenHV}</div>
                        <div className="font-mono text-xs text-slate-500">
                          {hv.maHV} · {hv.gioiTinh}
                        </div>
                      </td>
                      <td className="px-4 py-3 font-mono text-xs text-slate-700">{hv.soDienThoai}</td>
                      <td className="px-4 py-3">
                        <span
                          className={`inline-block rounded border px-2 py-0.5 text-xs font-semibold ${
                            RANK_BADGE[hv.maHangHienTai] || 'bg-slate-100 text-slate-700'
                          }`}
                        >
                          {hv.tenHang}
                        </span>
                        <span className="ml-2 font-mono text-xs text-slate-500">{hv.tongDiem} đ</span>
                      </td>
                      <td className="px-4 py-3 text-xs text-slate-600">
                        {formatDateTime(hv.lanCheckInCuoi)}
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>

          {/* Pagination */}
          <div className="flex items-center justify-between border-t border-slate-200 px-4 py-3 text-xs text-slate-600">
            <span>
              Trang {page} / {totalPages}
            </span>
            <div className="flex gap-2">
              <button
                type="button"
                disabled={page <= 1}
                onClick={() => setPage((p) => Math.max(1, p - 1))}
                className="rounded border border-slate-300 px-2.5 py-1 hover:bg-slate-50 disabled:opacity-40"
              >
                Trước
              </button>
              <button
                type="button"
                disabled={page >= totalPages}
                onClick={() => setPage((p) => p + 1)}
                className="rounded border border-slate-300 px-2.5 py-1 hover:bg-slate-50 disabled:opacity-40"
              >
                Sau
              </button>
            </div>
          </div>
        </div>

        {/* Detail Panel */}
        <div className="rounded-xl border border-slate-200 bg-white p-5 lg:col-span-5">
          {!selectedMaHV ? (
            <div className="flex h-64 flex-col items-center justify-center text-center text-slate-400">
              <Award className="mb-2 h-8 w-8 text-slate-300" />
              <p className="text-sm">Chọn một hội viên ở bảng bên trái để xem hồ sơ, lịch sử hạng và gói tập.</p>
            </div>
          ) : detailQuery.isLoading ? (
            <div className="py-12 text-center text-sm text-slate-400">Đang tải hồ sơ {selectedMaHV}...</div>
          ) : detailQuery.isError || !detailQuery.data ? (
            <div className="py-12 text-center text-sm text-red-600">Không thể tải hồ sơ hội viên.</div>
          ) : (
            <div className="space-y-5">
              <div className="flex items-start justify-between border-b border-slate-100 pb-4">
                <div>
                  <h2 className="text-lg font-bold text-slate-900">{detailQuery.data.data.member.tenHV}</h2>
                  <div className="mt-1 font-mono text-xs text-slate-500">
                    {detailQuery.data.data.member.maHV} · {detailQuery.data.data.member.soDienThoai} · ĐK:{' '}
                    {formatDate(detailQuery.data.data.member.ngayDangKy)}
                  </div>
                </div>
                <div className="text-right">
                  <span
                    className={`inline-block rounded border px-2.5 py-0.5 text-xs font-semibold ${
                      RANK_BADGE[detailQuery.data.data.member.maHangHienTai] || 'bg-slate-100'
                    }`}
                  >
                    {detailQuery.data.data.member.tenHang}
                  </span>
                  <div className="mt-1 text-xs font-semibold text-indigo-600">
                    {detailQuery.data.data.member.tongDiem} điểm tích lũy
                  </div>
                </div>
              </div>

              {/* Packages */}
              <div>
                <h3 className="mb-2 flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide text-slate-600">
                  <CreditCard className="h-3.5 w-3.5" />
                  Gói dịch vụ đã mua ({detailQuery.data.data.packages.length})
                </h3>
                {detailQuery.data.data.packages.length === 0 ? (
                  <p className="text-xs text-slate-400">Hội viên chưa mua gói tập nào.</p>
                ) : (
                  <div className="max-h-56 space-y-2 overflow-y-auto pr-1">
                    {detailQuery.data.data.packages.map((pkg) => (
                      <div key={pkg.maGoiDaMua} className="rounded-lg border border-slate-200 p-3 text-xs">
                        <div className="flex items-start justify-between gap-2">
                          <div>
                            <div className="font-semibold text-slate-900">{pkg.tenSPDV}</div>
                            <div className="mt-0.5 font-mono text-[11px] text-slate-500">
                              {pkg.maGoiDaMua} · {pkg.hinhThucSuDung}
                            </div>
                          </div>
                          <span className={`rounded border px-2 py-0.5 font-semibold ${PKG_BADGE[pkg.trangThai] || ''}`}>
                            {pkg.trangThai}
                          </span>
                        </div>
                        <div className="mt-2 flex flex-wrap items-center justify-between gap-2 text-[11px] text-slate-600">
                          <span>
                            Hạn: {formatDate(pkg.ngayKichHoat)} → {formatDate(pkg.ngayHetHan)}
                          </span>
                          <span>
                            {pkg.soBuoiConLai === null ? 'Không giới hạn buổi' : `Còn ${pkg.soBuoiConLai} buổi`}
                          </span>
                        </div>
                        {pkg.trangThai === 'Chưa kích hoạt' && (
                          <button
                            type="button"
                            disabled={activateMutation.isPending}
                            onClick={() => activateMutation.mutate(pkg.maGoiDaMua)}
                            className="mt-2 inline-flex items-center gap-1 rounded bg-indigo-600 px-2.5 py-1 text-[11px] font-semibold text-white hover:bg-indigo-700 disabled:opacity-50"
                          >
                            <CheckCircle2 className="h-3 w-3" />
                            Kích hoạt ngay
                          </button>
                        )}
                      </div>
                    ))}
                  </div>
                )}
              </div>

              {/* Rank History */}
              {detailQuery.data.data.rankHistory.length > 0 && (
                <div>
                  <h3 className="mb-2 flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide text-slate-600">
                    <Calendar className="h-3.5 w-3.5" />
                    Lịch sử nâng hạng (Chỉ nâng, không hạ)
                  </h3>
                  <div className="space-y-1.5">
                    {detailQuery.data.data.rankHistory.map((r) => (
                      <div
                        key={`${r.maHang}-${r.ngayDatHang}`}
                        className="flex items-center justify-between rounded bg-slate-50 px-3 py-1.5 text-xs"
                      >
                        <span className="font-medium text-slate-800">
                          {r.maHang} — {r.tenHang}
                        </span>
                        <span className="text-slate-500">{formatDate(r.ngayDatHang)}</span>
                      </div>
                    ))}
                  </div>
                </div>
              )}

              {/* Recent Check-ins */}
              {detailQuery.data.data.recentCheckins.length > 0 && (
                <div>
                  <h3 className="mb-2 flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide text-slate-600">
                    <Clock className="h-3.5 w-3.5" />
                    Check-in gần nhất tại chi nhánh
                  </h3>
                  <div className="space-y-1.5">
                    {detailQuery.data.data.recentCheckins.slice(0, 5).map((ci) => (
                      <div
                        key={ci.maCheckIn}
                        className="flex items-center justify-between rounded border border-slate-100 px-3 py-1.5 text-xs"
                      >
                        <div>
                          <span className="font-mono font-medium text-slate-800">{ci.maCheckIn}</span>{' '}
                          <span className="text-slate-500">({ci.maCN})</span>
                        </div>
                        <span className="text-slate-600">{formatDateTime(ci.thoiGianVao)}</span>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </div>
          )}
        </div>
      </div>

      {/* Register Modal */}
      {showRegisterModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/50 p-4">
          <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl">
            <div className="mb-4 flex items-center justify-between">
              <h2 className="text-lg font-bold text-slate-900">Đăng ký Hội viên mới</h2>
              <button
                type="button"
                onClick={() => setShowRegisterModal(false)}
                className="rounded-lg p-1 text-slate-400 hover:bg-slate-100"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <form onSubmit={handleRegisterSubmit} className="space-y-3">
              <div>
                <label className="mb-1 block text-xs font-semibold text-slate-700">Họ và tên *</label>
                <input
                  type="text"
                  required
                  value={form.tenHV}
                  onChange={(e) => setForm({ ...form, tenHV: e.target.value })}
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                  placeholder="Nguyễn Văn A"
                />
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="mb-1 block text-xs font-semibold text-slate-700">Số điện thoại *</label>
                  <input
                    type="text"
                    required
                    value={form.soDienThoai}
                    onChange={(e) => setForm({ ...form, soDienThoai: e.target.value })}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                    placeholder="0901234567"
                  />
                </div>
                <div>
                  <label className="mb-1 block text-xs font-semibold text-slate-700">CCCD / CMND *</label>
                  <input
                    type="text"
                    required
                    value={form.cccd}
                    onChange={(e) => setForm({ ...form, cccd: e.target.value })}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                    placeholder="079200012345"
                  />
                </div>
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="mb-1 block text-xs font-semibold text-slate-700">Giới tính *</label>
                  <select
                    value={form.gioiTinh}
                    onChange={(e) => setForm({ ...form, gioiTinh: e.target.value as 'Nam' | 'Nữ' })}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                  >
                    <option value="Nam">Nam</option>
                    <option value="Nữ">Nữ</option>
                  </select>
                </div>
                <div>
                  <label className="mb-1 block text-xs font-semibold text-slate-700">Ngày sinh</label>
                  <input
                    type="date"
                    value={form.ngaySinh || ''}
                    onChange={(e) => setForm({ ...form, ngaySinh: e.target.value })}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                  />
                </div>
              </div>

              <div>
                <label className="mb-1 block text-xs font-semibold text-slate-700">Email</label>
                <input
                  type="email"
                  value={form.email || ''}
                  onChange={(e) => setForm({ ...form, email: e.target.value })}
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                  placeholder="email@example.com"
                />
              </div>

              {formError && (
                <div className="rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-xs text-red-700">
                  {formError}
                </div>
              )}

              <div className="flex justify-end gap-2 pt-2">
                <button
                  type="button"
                  onClick={() => setShowRegisterModal(false)}
                  className="rounded-lg border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50"
                >
                  Hủy
                </button>
                <button
                  type="submit"
                  disabled={registerMutation.isPending}
                  className="inline-flex items-center gap-1.5 rounded-lg bg-indigo-600 px-4 py-2 text-sm font-semibold text-white hover:bg-indigo-700 disabled:opacity-50"
                >
                  <Plus className="h-4 w-4" />
                  {registerMutation.isPending ? 'Đang lưu...' : 'Xác nhận đăng ký'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}
