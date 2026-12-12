import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  CalendarClock,
  CheckCircle2,
  Plus,
  Search,
  XCircle,
} from 'lucide-react';
import React, { useState } from 'react';
import { activateMemberPackage, fetchMembers, MemberItem } from '../api/members';
import {
  bookPtAppointment,
  cancelPtAppointment,
  completePtAppointment,
  fetchMemberPtPackages,
  fetchPtAppointments,
  fetchPtMeta,
} from '../api/pt-schedule';
import { useAuth } from '../stores/auth-context';

const STATUS_BADGE: Record<string, string> = {
  'Đã đặt': 'bg-blue-50 text-blue-700 border-blue-200',
  'Đã hoàn thành': 'bg-emerald-50 text-emerald-700 border-emerald-200',
  'Đã hủy': 'bg-slate-100 text-slate-600 border-slate-200',
  'Không đến lớp': 'bg-amber-50 text-amber-800 border-amber-200',
};

export function PtSchedulePage() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const isHlv = user?.roleGroup === 'HLV';
  const canBook = user?.roleGroup === 'QLT' || user?.roleGroup === 'QLCN' || user?.roleGroup === 'LETAN';
  const canComplete = user?.roleGroup === 'QLT' || user?.roleGroup === 'QLCN' || user?.roleGroup === 'HLV';

  const [selectedBranch, setSelectedBranch] = useState(user?.maCN || 'CN01');
  const [filterDate, setFilterDate] = useState('');
  const [filterStatus, setFilterStatus] = useState('');
  const [searchQ, setSearchQ] = useState('');

  // Booking form state
  const [memberKeyword, setMemberKeyword] = useState('');
  const [selectedMember, setSelectedMember] = useState<MemberItem | null>(null);
  const [selectedGoi, setSelectedGoi] = useState('');
  const [selectedPT, setSelectedPT] = useState('');
  const [ngayTap, setNgayTap] = useState(() => new Date().toISOString().slice(0, 10));
  const [batDau, setBatDau] = useState('18:00');
  const [ketThuc, setKetThuc] = useState('19:00');

  const [feedback, setFeedback] = useState<{
    type: 'success' | 'error' | 'conflict';
    text: string;
  } | null>(null);

  const metaQuery = useQuery({
    queryKey: ['pt-meta', selectedBranch],
    queryFn: () => fetchPtMeta(user?.maCN || selectedBranch),
  });

  const scheduleQuery = useQuery({
    queryKey: ['pt-schedule', selectedBranch, filterDate, filterStatus, searchQ],
    queryFn: () =>
      fetchPtAppointments({
        maCN: user?.maCN || selectedBranch,
        ngay: filterDate || undefined,
        trangThai: filterStatus || undefined,
        q: searchQ.trim() || undefined,
      }),
  });

  const memberSearchQuery = useQuery({
    queryKey: ['pt-members', memberKeyword],
    queryFn: () => fetchMembers({ q: memberKeyword.trim(), page: 1, limit: 6 }),
    enabled: canBook && memberKeyword.trim().length > 0,
  });

  const memberPkgsQuery = useQuery({
    queryKey: ['pt-member-pkgs', selectedMember?.maHV],
    queryFn: () => fetchMemberPtPackages(selectedMember!.maHV),
    enabled: canBook && Boolean(selectedMember?.maHV),
  });

  const bookMutation = useMutation({
    mutationFn: bookPtAppointment,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đặt lịch PT thành công: ${res.data.maLichHen} (${ngayTap} · ${batDau}–${ketThuc}).`,
      });
      void queryClient.invalidateQueries({ queryKey: ['pt-schedule'] });
      void queryClient.invalidateQueries({ queryKey: ['pt-member-pkgs', selectedMember?.maHV] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as {
        response?: { status?: number; data?: { error?: { message?: string; pgCode?: string } } };
      };
      const status = axiosErr.response?.status;
      const pgCode = axiosErr.response?.data?.error?.pgCode;
      const msg = axiosErr.response?.data?.error?.message || 'Đặt lịch PT thất bại.';
      setFeedback({
        type: status === 409 || pgCode === '23P01' ? 'conflict' : 'error',
        text: `${pgCode ? `[${pgCode}] ` : ''}${msg}`,
      });
    },
  });

  const cancelMutation = useMutation({
    mutationFn: cancelPtAppointment,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã hủy lịch hẹn ${res.data.maLichHen}.`,
      });
      void queryClient.invalidateQueries({ queryKey: ['pt-schedule'] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setFeedback({
        type: 'error',
        text: axiosErr.response?.data?.error?.message || 'Không thể hủy lịch hẹn.',
      });
    },
  });

  const completeMutation = useMutation({
    mutationFn: completePtAppointment,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã xác nhận hoàn thành buổi PT ${res.data.maLichHen}.`,
      });
      void queryClient.invalidateQueries({ queryKey: ['pt-schedule'] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setFeedback({
        type: 'error',
        text: axiosErr.response?.data?.error?.message || 'Không thể xác nhận hoàn thành.',
      });
    },
  });

  const activateMutation = useMutation({
    mutationFn: (maGoi: string) => activateMemberPackage(maGoi),
    onSuccess: (res) => {
      setFeedback({ type: 'success', text: `Đã kích hoạt gói ${res.data.maGoiDaMua}.` });
      void queryClient.invalidateQueries({ queryKey: ['pt-member-pkgs', selectedMember?.maHV] });
    },
  });

  const handleBookSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedMember || !selectedGoi || !selectedPT) return;
    setFeedback(null);
    bookMutation.mutate({
      maHV: selectedMember.maHV,
      maGoiDaMua: selectedGoi,
      maPT: selectedPT,
      maCN: user?.maCN || selectedBranch,
      ngayTap,
      batDau,
      ketThuc,
    });
  };

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Lịch hẹn PT 1:1 (QT05)</h1>
          <p className="mt-1 text-xs text-slate-500">
            {isHlv
              ? 'Xem lịch dạy từ v_hlv_lich_cua_toi và xác nhận hoàn thành buổi tập (fn_xac_nhan_hoan_thanh_pt)'
              : 'Chống Overbooking trực tiếp bằng GiST Exclusion Constraint (SQLSTATE 23P01 → HTTP 409 Conflict)'}
          </p>
        </div>

        {!isHlv &&
          (user?.maCN ? (
            <span className="rounded-lg border border-indigo-200 bg-indigo-50 px-3 py-1.5 text-xs font-semibold text-indigo-700">
              Chi nhánh: {user.maCN}
            </span>
          ) : (
            <select
              value={selectedBranch}
              onChange={(e) => setSelectedBranch(e.target.value)}
              className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold text-slate-700"
            >
              {(metaQuery.data?.data.branches || [{ maCN: 'CN01', tenCN: 'CN01' }]).map((b) => (
                <option key={b.maCN} value={b.maCN}>
                  {b.maCN} — {b.tenCN}
                </option>
              ))}
            </select>
          ))}
      </div>

      {feedback && (
        <div
          className={`flex items-start gap-2.5 rounded-xl border px-4 py-3 text-sm ${
            feedback.type === 'success'
              ? 'border-emerald-200 bg-emerald-50 text-emerald-800'
              : feedback.type === 'conflict'
                ? 'border-amber-300 bg-amber-50 text-amber-900'
                : 'border-red-200 bg-red-50 text-red-800'
          }`}
        >
          {feedback.type === 'success' ? (
            <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0" />
          ) : feedback.type === 'conflict' ? (
            <AlertTriangle className="mt-0.5 h-4 w-4 shrink-0 text-amber-600" />
          ) : (
            <XCircle className="mt-0.5 h-4 w-4 shrink-0" />
          )}
          <span className="flex-1">{feedback.text}</span>
          <button type="button" onClick={() => setFeedback(null)} className="text-xs font-semibold underline">
            Đóng
          </button>
        </div>
      )}

      <div className="grid gap-5 lg:grid-cols-12">
        {/* Booking Form (QLT / QLCN / LETAN) */}
        {canBook && (
          <form
            onSubmit={handleBookSubmit}
            className="space-y-4 rounded-xl border border-slate-200 bg-white p-5 lg:col-span-4"
          >
            <div className="flex items-center gap-2 border-b border-slate-100 pb-3">
              <CalendarClock className="h-4 w-4 text-indigo-600" />
              <h2 className="text-sm font-bold text-slate-900">Đặt lịch PT 1:1 mới</h2>
            </div>

            {/* Member */}
            <div>
              <label className="mb-1 block text-xs font-semibold text-slate-700">1. Hội viên *</label>
              <input
                type="text"
                value={memberKeyword}
                onChange={(e) => setMemberKeyword(e.target.value)}
                placeholder="Tìm Mã HV, Tên hoặc SĐT..."
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs focus:border-indigo-500 focus:outline-none"
              />
              {memberSearchQuery.data?.data.items && !selectedMember && (
                <div className="mt-1 max-h-36 divide-y divide-slate-100 overflow-y-auto rounded-lg border border-slate-200">
                  {memberSearchQuery.data.data.items.map((hv) => (
                    <button
                      key={hv.maHV}
                      type="button"
                      onClick={() => {
                        setSelectedMember(hv);
                        setSelectedGoi('');
                        setMemberKeyword('');
                      }}
                      className="flex w-full justify-between px-3 py-1.5 text-left text-xs hover:bg-indigo-50"
                    >
                      <span className="font-medium text-slate-900">
                        {hv.tenHV} ({hv.maHV})
                      </span>
                      <span className="text-slate-400">{hv.soDienThoai}</span>
                    </button>
                  ))}
                </div>
              )}
              {selectedMember && (
                <div className="mt-1.5 flex items-center justify-between rounded-lg bg-indigo-50 px-3 py-1.5 text-xs">
                  <span className="font-semibold text-indigo-900">
                    {selectedMember.tenHV} ({selectedMember.maHV})
                  </span>
                  <button
                    type="button"
                    onClick={() => {
                      setSelectedMember(null);
                      setSelectedGoi('');
                    }}
                    className="text-indigo-700 underline"
                  >
                    Đổi
                  </button>
                </div>
              )}
            </div>

            {/* PT Package */}
            <div>
              <label className="mb-1 block text-xs font-semibold text-slate-700">2. Gói PT 1:1 *</label>
              <select
                value={selectedGoi}
                onChange={(e) => setSelectedGoi(e.target.value)}
                required
                disabled={!selectedMember}
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs disabled:bg-slate-50"
              >
                <option value="">-- Chọn gói PT --</option>
                {(memberPkgsQuery.data?.data || []).map((pkg) => (
                  <option
                    key={pkg.maGoiDaMua}
                    value={pkg.maGoiDaMua}
                    disabled={pkg.trangThai !== 'Đang dùng'}
                  >
                    {pkg.maGoiDaMua} · {pkg.tenSPDV} ({pkg.trangThai}, còn {pkg.soBuoiConLai ?? '∞'} buổi)
                  </option>
                ))}
              </select>
              {(memberPkgsQuery.data?.data || [])
                .filter((p) => p.trangThai === 'Chưa kích hoạt')
                .map((p) => (
                  <button
                    key={p.maGoiDaMua}
                    type="button"
                    onClick={() => activateMutation.mutate(p.maGoiDaMua)}
                    className="mt-1.5 text-[11px] font-semibold text-amber-700 underline"
                  >
                    Kích hoạt gói {p.maGoiDaMua}
                  </button>
                ))}
            </div>

            {/* PT */}
            <div>
              <label className="mb-1 block text-xs font-semibold text-slate-700">3. Huấn luyện viên (PT) *</label>
              <select
                value={selectedPT}
                onChange={(e) => setSelectedPT(e.target.value)}
                required
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
              >
                <option value="">-- Chọn PT tại {user?.maCN || selectedBranch} --</option>
                {(metaQuery.data?.data.pts || []).map((pt) => (
                  <option key={pt.maNV} value={pt.maNV}>
                    {pt.maNV} — {pt.tenNV || pt.maNV}
                  </option>
                ))}
              </select>
            </div>

            {/* Date & Time */}
            <div>
              <label className="mb-1 block text-xs font-semibold text-slate-700">4. Ngày &amp; Khung giờ *</label>
              <input
                type="date"
                value={ngayTap}
                onChange={(e) => setNgayTap(e.target.value)}
                required
                className="mb-2 w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
              />
              <div className="grid grid-cols-2 gap-2">
                <input
                  type="time"
                  value={batDau}
                  onChange={(e) => setBatDau(e.target.value)}
                  required
                  className="rounded-lg border border-slate-300 px-3 py-2 text-xs"
                />
                <input
                  type="time"
                  value={ketThuc}
                  onChange={(e) => setKetThuc(e.target.value)}
                  required
                  className="rounded-lg border border-slate-300 px-3 py-2 text-xs"
                />
              </div>
            </div>

            <button
              type="submit"
              disabled={!selectedMember || !selectedGoi || !selectedPT || bookMutation.isPending}
              className="flex w-full items-center justify-center gap-1.5 rounded-xl bg-indigo-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-indigo-700 disabled:opacity-40"
            >
              <Plus className="h-4 w-4" />
              {bookMutation.isPending ? 'Đang kiểm tra GiST & Đặt lịch...' : 'Đặt lịch PT 1:1'}
            </button>
          </form>
        )}

        {/* Schedule List */}
        <div className={`space-y-4 ${canBook ? 'lg:col-span-8' : 'lg:col-span-12'}`}>
          <div className="flex flex-wrap items-center gap-2 rounded-xl border border-slate-200 bg-white p-3">
            <div className="relative min-w-[180px] flex-1">
              <Search className="pointer-events-none absolute left-3 top-2.5 h-4 w-4 text-slate-400" />
              <input
                type="text"
                value={searchQ}
                onChange={(e) => setSearchQ(e.target.value)}
                placeholder="Tìm mã lịch, Mã HV, Tên HV..."
                className="w-full rounded-lg border border-slate-300 py-1.5 pl-9 pr-3 text-xs focus:border-indigo-500 focus:outline-none"
              />
            </div>
            <input
              type="date"
              value={filterDate}
              onChange={(e) => setFilterDate(e.target.value)}
              className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
            />
            <select
              value={filterStatus}
              onChange={(e) => setFilterStatus(e.target.value)}
              className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
            >
              <option value="">Tất cả trạng thái</option>
              <option value="Đã đặt">Đã đặt</option>
              <option value="Đã hoàn thành">Đã hoàn thành</option>
              <option value="Đã hủy">Đã hủy</option>
            </select>
          </div>

          <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
            <div className="overflow-x-auto">
              <table className="w-full text-left text-sm">
                <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                  <tr>
                    <th className="px-4 py-3">Mã lịch / CN</th>
                    <th className="px-4 py-3">PT &amp; Hội viên</th>
                    <th className="px-4 py-3">Ngày &amp; Giờ</th>
                    <th className="px-4 py-3">Trạng thái</th>
                    <th className="px-4 py-3">Thao tác</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {scheduleQuery.isLoading ? (
                    <tr>
                      <td colSpan={5} className="px-4 py-8 text-center text-xs text-slate-400">
                        Đang tải lịch hẹn PT...
                      </td>
                    </tr>
                  ) : (scheduleQuery.data?.data || []).length === 0 ? (
                    <tr>
                      <td colSpan={5} className="px-4 py-8 text-center text-xs text-slate-400">
                        Không có lịch hẹn nào khớp bộ lọc.
                      </td>
                    </tr>
                  ) : (
                    (scheduleQuery.data?.data || []).map((lh) => (
                      <tr key={lh.maLichHen} className="hover:bg-slate-50">
                        <td className="px-4 py-3 font-mono text-xs">
                          <div className="font-bold text-slate-900">{lh.maLichHen}</div>
                          <div className="text-slate-400">{lh.maCN}</div>
                        </td>
                        <td className="px-4 py-3 text-xs">
                          <div className="font-semibold text-slate-900">HV: {lh.tenHV} ({lh.maHV})</div>
                          <div className="font-mono text-slate-500">PT: {lh.maPT}</div>
                        </td>
                        <td className="px-4 py-3 font-mono text-xs text-slate-700">
                          <div>{new Date(lh.ngayTap).toLocaleDateString('vi-VN')}</div>
                          <div className="text-slate-500">
                            {lh.batDau.slice(0, 5)} – {lh.ketThuc.slice(0, 5)}
                          </div>
                        </td>
                        <td className="px-4 py-3">
                          <span
                            className={`inline-block rounded border px-2 py-0.5 text-xs font-semibold ${
                              STATUS_BADGE[lh.trangThai] || 'bg-slate-100'
                            }`}
                          >
                            {lh.trangThai}
                          </span>
                        </td>
                        <td className="px-4 py-3">
                          {lh.trangThai === 'Đã đặt' && (
                            <div className="flex flex-wrap gap-1.5">
                              {canComplete && (
                                <button
                                  type="button"
                                  disabled={completeMutation.isPending}
                                  onClick={() => completeMutation.mutate(lh.maLichHen)}
                                  className="rounded bg-emerald-600 px-2.5 py-1 text-[11px] font-semibold text-white hover:bg-emerald-700"
                                >
                                  Hoàn thành
                                </button>
                              )}
                              {canBook && (
                                <button
                                  type="button"
                                  disabled={cancelMutation.isPending}
                                  onClick={() => cancelMutation.mutate(lh.maLichHen)}
                                  className="rounded border border-red-200 bg-red-50 px-2.5 py-1 text-[11px] font-semibold text-red-700 hover:bg-red-100"
                                >
                                  Hủy
                                </button>
                              )}
                            </div>
                          )}
                        </td>
                      </tr>
                    ))
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
