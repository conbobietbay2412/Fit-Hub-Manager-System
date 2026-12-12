import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  ArrowRightLeft,
  Calculator,
  CheckCircle2,
  Star,
  Users,
  Wallet,
} from 'lucide-react';
import React, { useState } from 'react';
import {
  closeMonthlyCommission,
  fetchStaffData,
  transferStaffBranch,
} from '../api/staff';
import { useAuth } from '../stores/auth-context';

function formatVnd(val: string | number | null | undefined) {
  if (val === null || val === undefined) return '—';
  return `${Number(val).toLocaleString('vi-VN')} ₫`;
}

export function StaffCommissionPage() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const isQlt = user?.roleGroup === 'QLT';
  const isHlv = user?.roleGroup === 'HLV';

  const [selectedBranch, setSelectedBranch] = useState(user?.maCN || '');
  const [tab, setTab] = useState<'staff' | 'assignments' | 'commissions' | 'hlv'>(
    isHlv ? 'hlv' : 'staff'
  );
  const [feedback, setFeedback] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  // Transfer staff (QLT)
  const [transferMaNV, setTransferMaNV] = useState('');
  const [transferMaCNMoi, setTransferMaCNMoi] = useState('CN02');
  const [transferNgay, setTransferNgay] = useState(() => new Date().toISOString().slice(0, 10));

  // Close commission (QLT)
  const [thang, setThang] = useState(5);
  const [nam, setNam] = useState(2026);

  const staffQuery = useQuery({
    queryKey: ['staff', selectedBranch],
    queryFn: () => fetchStaffData({ maCN: user?.maCN || selectedBranch || undefined }),
  });

  const onError = (err: unknown, fallback: string) => {
    const axiosErr = err as { response?: { data?: { error?: { message?: string; pgCode?: string } } } };
    const pgCode = axiosErr.response?.data?.error?.pgCode;
    setFeedback({
      type: 'error',
      text: `${pgCode ? `[${pgCode}] ` : ''}${axiosErr.response?.data?.error?.message || fallback}`,
    });
  };

  const transferMut = useMutation({
    mutationFn: transferStaffBranch,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã điều chuyển nhân sự thành công (Mã phân công mới: ${res.data.maPhanCong}).`,
      });
      void queryClient.invalidateQueries({ queryKey: ['staff'] });
    },
    onError: (err) => onError(err, 'Điều chuyển nhân sự thất bại.'),
  });

  const closeMut = useMutation({
    mutationFn: closeMonthlyCommission,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã chốt/tra cứu hoa hồng kỳ ${thang}/${nam}: ${res.data.length} bản ghi HLV-Chi nhánh.`,
      });
      void queryClient.invalidateQueries({ queryKey: ['staff'] });
    },
    onError: (err) => onError(err, 'Chốt hoa hồng thất bại.'),
  });

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Nhân sự, Phân công &amp; Hoa hồng (QT09)</h1>
          <p className="mt-1 text-xs text-slate-500">
            {isHlv
              ? 'Xem buổi dạy lớp (v_hlv_buoi_day_cua_toi) & đánh giá của bản thân (v_hlv_danh_gia_cua_toi)'
              : isQlt
                ? 'Toàn quyền xem lương cơ bản (v_nhanvien_luong_toan_chuoi), điều chuyển nhân sự & chốt hoa hồng tháng'
                : 'Xem nhân sự chi nhánh (v_nhanvien_chi_nhanh — tự động ẩn LuongCoBan), lịch sử phân công & bảng hoa hồng'}
          </p>
        </div>

        {!isHlv && (
          <div className="flex flex-wrap items-center gap-2">
            <div className="flex rounded-lg border border-slate-200 bg-white p-0.5 text-xs font-semibold">
              <button
                type="button"
                onClick={() => setTab('staff')}
                className={`rounded-md px-3 py-1.5 ${tab === 'staff' ? 'bg-indigo-600 text-white' : 'text-slate-600'}`}
              >
                Nhân sự ({staffQuery.data?.data.staff.length ?? 0})
              </button>
              <button
                type="button"
                onClick={() => setTab('assignments')}
                className={`rounded-md px-3 py-1.5 ${tab === 'assignments' ? 'bg-indigo-600 text-white' : 'text-slate-600'}`}
              >
                Phân công ({staffQuery.data?.data.assignments.length ?? 0})
              </button>
              <button
                type="button"
                onClick={() => setTab('commissions')}
                className={`rounded-md px-3 py-1.5 ${tab === 'commissions' ? 'bg-indigo-600 text-white' : 'text-slate-600'}`}
              >
                Hoa hồng ({staffQuery.data?.data.commissions.length ?? 0})
              </button>
            </div>

            {isQlt && (
              <select
                value={selectedBranch}
                onChange={(e) => setSelectedBranch(e.target.value)}
                className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold"
              >
                <option value="">Tất cả chi nhánh</option>
                {(staffQuery.data?.data.branches || []).map((b) => (
                  <option key={b.maCN} value={b.maCN}>
                    {b.maCN} — {b.tenCN}
                  </option>
                ))}
              </select>
            )}
          </div>
        )}
      </div>

      {feedback && (
        <div
          className={`flex items-start gap-2.5 rounded-xl border px-4 py-3 text-sm ${
            feedback.type === 'success'
              ? 'border-emerald-200 bg-emerald-50 text-emerald-800'
              : 'border-red-200 bg-red-50 text-red-800'
          }`}
        >
          {feedback.type === 'success' ? (
            <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0" />
          ) : (
            <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
          )}
          <span className="flex-1">{feedback.text}</span>
          <button type="button" onClick={() => setFeedback(null)} className="text-xs font-semibold underline">
            Đóng
          </button>
        </div>
      )}

      {/* HLV Personal View */}
      {isHlv ? (
        <div className="grid gap-5 lg:grid-cols-2">
          <div className="rounded-xl border border-slate-200 bg-white p-5">
            <h2 className="mb-3 flex items-center gap-2 text-sm font-bold text-slate-900">
              <Users className="h-4 w-4 text-indigo-600" />
              Buổi dạy lớp của tôi ({staffQuery.data?.data.mySessions.length ?? 0})
            </h2>
            <div className="max-h-96 space-y-2 overflow-y-auto">
              {(staffQuery.data?.data.mySessions || []).map((s) => (
                <div key={s.maBuoiHoc} className="rounded-lg border border-slate-100 p-3 text-xs">
                  <div className="flex justify-between font-semibold text-slate-900">
                    <span>{s.tenLop}</span>
                    <span className="rounded bg-slate-100 px-2 py-0.5">{s.trangThai}</span>
                  </div>
                  <div className="mt-1 font-mono text-slate-500">
                    {s.maBuoiHoc} · Phòng {s.maPhong} · {new Date(s.ngayHoc).toLocaleDateString('vi-VN')} (
                    {s.gioBatDau.slice(0, 5)}–{s.gioKetThuc.slice(0, 5)})
                  </div>
                </div>
              ))}
            </div>
          </div>

          <div className="rounded-xl border border-slate-200 bg-white p-5">
            <h2 className="mb-3 flex items-center gap-2 text-sm font-bold text-slate-900">
              <Star className="h-4 w-4 text-amber-500" />
              Đánh giá từ Hội viên (ẩn danh) ({staffQuery.data?.data.myRatings.length ?? 0})
            </h2>
            <div className="max-h-96 space-y-2 overflow-y-auto">
              {(staffQuery.data?.data.myRatings || []).map((dg) => (
                <div key={dg.maDanhGia} className="rounded-lg border border-slate-100 p-3 text-xs">
                  <div className="flex items-center justify-between">
                    <span className="font-mono font-semibold text-slate-700">
                      {dg.maLichHen || dg.maBuoiHoc}
                    </span>
                    <span className="font-bold text-amber-600">{'★'.repeat(dg.diemDanhGia)} ({dg.diemDanhGia}/5)</span>
                  </div>
                  {dg.nhanXet && <p className="mt-1 text-slate-600">"{dg.nhanXet}"</p>}
                </div>
              ))}
            </div>
          </div>
        </div>
      ) : (
        <div className="grid gap-5 lg:grid-cols-12">
          {/* Left Table */}
          <div className={isQlt ? 'lg:col-span-8' : 'lg:col-span-12'}>
            <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
              <div className="overflow-x-auto">
                {tab === 'staff' && (
                  <table className="w-full text-left text-sm">
                    <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                      <tr>
                        <th className="px-4 py-3">Nhân viên</th>
                        <th className="px-4 py-3">Vai trò / CN</th>
                        <th className="px-4 py-3">SĐT</th>
                        {isQlt && <th className="px-4 py-3">Lương cơ bản</th>}
                        <th className="px-4 py-3">HH / buổi</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {(staffQuery.data?.data.staff || []).map((nv) => (
                        <tr
                          key={nv.maNV}
                          onClick={() => isQlt && setTransferMaNV(nv.maNV)}
                          className={isQlt ? 'cursor-pointer hover:bg-indigo-50/40' : 'hover:bg-slate-50'}
                        >
                          <td className="px-4 py-3 text-xs">
                            <div className="font-semibold text-slate-900">{nv.tenNV}</div>
                            <div className="font-mono text-slate-500">{nv.maNV}</div>
                          </td>
                          <td className="px-4 py-3 text-xs">
                            <span className="rounded bg-slate-100 px-2 py-0.5 font-semibold text-slate-700">
                              {nv.maVaiTro}
                            </span>
                            <span className="ml-2 font-mono text-slate-500">{nv.maCN || 'Toàn chuỗi'}</span>
                          </td>
                          <td className="px-4 py-3 font-mono text-xs text-slate-600">{nv.soDienThoai}</td>
                          {isQlt && (
                            <td className="px-4 py-3 font-mono text-xs font-semibold text-slate-900">
                              {formatVnd(nv.luongCoBan)}
                            </td>
                          )}
                          <td className="px-4 py-3 font-mono text-xs text-slate-700">
                            {formatVnd(nv.mucHoaHongBuoi)}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}

                {tab === 'assignments' && (
                  <table className="w-full text-left text-sm">
                    <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                      <tr>
                        <th className="px-4 py-3">Mã PC</th>
                        <th className="px-4 py-3">Nhân viên</th>
                        <th className="px-4 py-3">Chi nhánh</th>
                        <th className="px-4 py-3">Hiệu lực</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {(staffQuery.data?.data.assignments || []).map((pc) => (
                        <tr key={pc.maPhanCong} className="hover:bg-slate-50">
                          <td className="px-4 py-3 font-mono text-xs font-semibold text-slate-900">
                            {pc.maPhanCong}
                          </td>
                          <td className="px-4 py-3 text-xs">
                            <div className="font-semibold text-slate-900">{pc.tenNV}</div>
                            <div className="font-mono text-slate-500">{pc.maNV}</div>
                          </td>
                          <td className="px-4 py-3 font-mono text-xs font-semibold text-indigo-700">{pc.maCN}</td>
                          <td className="px-4 py-3 text-xs text-slate-600">
                            {new Date(pc.ngayBatDau).toLocaleDateString('vi-VN')} →{' '}
                            {pc.ngayKetThuc ? new Date(pc.ngayKetThuc).toLocaleDateString('vi-VN') : 'Hiện tại'}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}

                {tab === 'commissions' && (
                  <table className="w-full text-left text-sm">
                    <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                      <tr>
                        <th className="px-4 py-3">Kỳ / CN</th>
                        <th className="px-4 py-3">HLV</th>
                        <th className="px-4 py-3">Số buổi</th>
                        <th className="px-4 py-3">Tổng hoa hồng</th>
                        <th className="px-4 py-3">Ngày chốt</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {(staffQuery.data?.data.commissions || []).map((hh) => (
                        <tr key={hh.maBangHH} className="hover:bg-slate-50">
                          <td className="px-4 py-3 font-mono text-xs">
                            <div className="font-bold text-slate-900">
                              {hh.thang}/{hh.nam}
                            </div>
                            <div className="text-slate-400">{hh.maCN}</div>
                          </td>
                          <td className="px-4 py-3 text-xs">
                            <div className="font-semibold text-slate-900">{hh.tenHLV}</div>
                            <div className="font-mono text-slate-500">{hh.maHLV}</div>
                          </td>
                          <td className="px-4 py-3 font-mono text-xs font-semibold text-slate-900">
                            {hh.soBuoiHoanThanh}
                          </td>
                          <td className="px-4 py-3 font-mono text-xs font-bold text-emerald-700">
                            {formatVnd(hh.tongHoaHong)}
                          </td>
                          <td className="px-4 py-3 text-xs text-slate-500">
                            {new Date(hh.ngayChot).toLocaleDateString('vi-VN')}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}
              </div>
            </div>
          </div>

          {/* Right QLT Actions */}
          {isQlt && (
            <div className="space-y-4 lg:col-span-4">
              {/* Transfer Staff */}
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  if (!transferMaNV.trim()) return;
                  transferMut.mutate({
                    maNV: transferMaNV.trim(),
                    maCNMoi: transferMaCNMoi,
                    ngayHieuLuc: transferNgay,
                  });
                }}
                className="space-y-3 rounded-xl border border-slate-200 bg-white p-4"
              >
                <div className="flex items-center gap-2 border-b border-slate-100 pb-2 text-sm font-bold text-slate-900">
                  <ArrowRightLeft className="h-4 w-4 text-indigo-600" />
                  Điều chuyển Nhân sự (fn_dieu_chuyen_nhan_su)
                </div>
                <input
                  type="text"
                  value={transferMaNV}
                  onChange={(e) => setTransferMaNV(e.target.value)}
                  placeholder="Chọn hoặc nhập Mã NV (VD: NV016)"
                  required
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 font-mono text-xs"
                />
                <div className="grid grid-cols-2 gap-2">
                  <select
                    value={transferMaCNMoi}
                    onChange={(e) => setTransferMaCNMoi(e.target.value)}
                    className="rounded-lg border border-slate-300 px-2.5 py-2 text-xs"
                  >
                    {(staffQuery.data?.data.branches || []).map((b) => (
                      <option key={b.maCN} value={b.maCN}>
                        {b.maCN}
                      </option>
                    ))}
                  </select>
                  <input
                    type="date"
                    value={transferNgay}
                    onChange={(e) => setTransferNgay(e.target.value)}
                    required
                    className="rounded-lg border border-slate-300 px-2.5 py-2 text-xs"
                  />
                </div>
                <button
                  type="submit"
                  disabled={!transferMaNV.trim() || transferMut.isPending}
                  className="flex w-full items-center justify-center gap-1.5 rounded-lg bg-indigo-600 px-3 py-2 text-xs font-bold text-white hover:bg-indigo-700 disabled:opacity-40"
                >
                  <ArrowRightLeft className="h-3.5 w-3.5" />
                  Xác nhận điều chuyển (GiST R2)
                </button>
              </form>

              {/* Close Commission */}
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  closeMut.mutate({ thang, nam });
                }}
                className="space-y-3 rounded-xl border border-slate-200 bg-white p-4"
              >
                <div className="flex items-center gap-2 border-b border-slate-100 pb-2 text-sm font-bold text-slate-900">
                  <Wallet className="h-4 w-4 text-emerald-600" />
                  Chốt Hoa hồng Tháng (fn_chot_hoa_hong)
                </div>
                <div className="grid grid-cols-2 gap-2">
                  <div>
                    <label className="mb-1 block text-[11px] text-slate-500">Tháng</label>
                    <input
                      type="number"
                      min={1}
                      max={12}
                      value={thang}
                      onChange={(e) => setThang(Number(e.target.value))}
                      className="w-full rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
                    />
                  </div>
                  <div>
                    <label className="mb-1 block text-[11px] text-slate-500">Năm</label>
                    <input
                      type="number"
                      min={2020}
                      max={2100}
                      value={nam}
                      onChange={(e) => setNam(Number(e.target.value))}
                      className="w-full rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
                    />
                  </div>
                </div>
                <button
                  type="submit"
                  disabled={closeMut.isPending}
                  className="flex w-full items-center justify-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-2 text-xs font-bold text-white hover:bg-emerald-700 disabled:opacity-40"
                >
                  <Calculator className="h-3.5 w-3.5" />
                  Chốt / Xem kỳ hoa hồng
                </button>
              </form>
            </div>
          )}
        </div>
      )}
    </div>
  );
}
