import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  ArrowRightLeft,
  Calendar,
  CheckCircle2,
  Dumbbell,
  Plus,
  UserPlus,
  XCircle,
} from 'lucide-react';
import React, { useState } from 'react';
import {
  cancelClassRegistration,
  createClass,
  fetchClassesData,
  fetchMemberClassPackages,
  registerClass,
  transferClassRegistration,
} from '../api/classes';
import { fetchMembers, MemberItem } from '../api/members';
import { useAuth } from '../stores/auth-context';

export function ClassesPage() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const isHlv = user?.roleGroup === 'HLV';
  const canOpenClass = user?.roleGroup === 'QLT' || user?.roleGroup === 'QLCN';
  const canRegister = user?.roleGroup === 'QLT' || user?.roleGroup === 'QLCN' || user?.roleGroup === 'LETAN';

  const [selectedBranch, setSelectedBranch] = useState(user?.maCN || 'CN01');
  const [tab, setTab] = useState<'classes' | 'sessions'>(isHlv ? 'sessions' : 'classes');
  const [feedback, setFeedback] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  // Open class form
  const [tenLop, setTenLop] = useState('');
  const [maPhong, setMaPhong] = useState('');
  const [maDV, setMaDV] = useState('');
  const [soLuongToiDa, setSoLuongToiDa] = useState(20);
  const [ngayBatDau, setNgayBatDau] = useState(() => new Date().toISOString().slice(0, 10));
  const [ngayKetThuc, setNgayKetThuc] = useState(() => {
    const d = new Date();
    d.setMonth(d.getMonth() + 2);
    return d.toISOString().slice(0, 10);
  });

  // Register class form
  const [memberKeyword, setMemberKeyword] = useState('');
  const [selectedMember, setSelectedMember] = useState<MemberItem | null>(null);
  const [selectedGoi, setSelectedGoi] = useState('');
  const [selectedLop, setSelectedLop] = useState('');

  // Cancel / Transfer registration
  const [maDangKyInput, setMaDangKyInput] = useState('');
  const [targetLopMoi, setTargetLopMoi] = useState('');

  const classesQuery = useQuery({
    queryKey: ['classes', selectedBranch],
    queryFn: () => fetchClassesData(user?.maCN || selectedBranch),
  });

  const memberSearchQuery = useQuery({
    queryKey: ['classes-members', memberKeyword],
    queryFn: () => fetchMembers({ q: memberKeyword.trim(), page: 1, limit: 6 }),
    enabled: canRegister && memberKeyword.trim().length > 0,
  });

  const memberPkgsQuery = useQuery({
    queryKey: ['classes-member-pkgs', selectedMember?.maHV],
    queryFn: () => fetchMemberClassPackages(selectedMember!.maHV),
    enabled: canRegister && Boolean(selectedMember?.maHV),
  });

  const onMutationError = (err: unknown, fallback: string) => {
    const axiosErr = err as { response?: { data?: { error?: { message?: string; pgCode?: string } } } };
    const pgCode = axiosErr.response?.data?.error?.pgCode;
    setFeedback({
      type: 'error',
      text: `${pgCode ? `[${pgCode}] ` : ''}${axiosErr.response?.data?.error?.message || fallback}`,
    });
  };

  const createClassMut = useMutation({
    mutationFn: createClass,
    onSuccess: (res) => {
      setFeedback({ type: 'success', text: `Đã mở lớp học mới: ${res.data.maLopHoc}.` });
      setTenLop('');
      void queryClient.invalidateQueries({ queryKey: ['classes'] });
    },
    onError: (err) => onMutationError(err, 'Không thể mở lớp học.'),
  });

  const registerMut = useMutation({
    mutationFn: registerClass,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đăng ký lớp thành công! Mã đăng ký: ${res.data.maDangKy} (đã tự động tăng sĩ số lớp).`,
      });
      setMaDangKyInput(res.data.maDangKy);
      void queryClient.invalidateQueries({ queryKey: ['classes'] });
    },
    onError: (err) => onMutationError(err, 'Đăng ký lớp thất bại.'),
  });

  const cancelMut = useMutation({
    mutationFn: cancelClassRegistration,
    onSuccess: (res) => {
      setFeedback({ type: 'success', text: `Đã hủy đăng ký ${res.data.maDangKy} (${res.data.trangThai}).` });
      void queryClient.invalidateQueries({ queryKey: ['classes'] });
    },
    onError: (err) => onMutationError(err, 'Hủy đăng ký thất bại.'),
  });

  const transferMut = useMutation({
    mutationFn: ({ maDangKy, maLopHocMoi }: { maDangKy: string; maLopHocMoi: string }) =>
      transferClassRegistration(maDangKy, { maLopHocMoi }),
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã chuyển lớp thành công: ${res.data.maDangKyCu} → ${res.data.maDangKyMoi}.`,
      });
      setMaDangKyInput(res.data.maDangKyMoi);
      void queryClient.invalidateQueries({ queryKey: ['classes'] });
    },
    onError: (err) => onMutationError(err, 'Chuyển lớp thất bại.'),
  });

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Lớp học Yoga / GroupX (QT06)</h1>
          <p className="mt-1 text-xs text-slate-500">
            {isHlv
              ? 'Lịch buổi dạy của tôi (v_hlv_buoi_day_cua_toi)'
              : 'Quản lý lớp học (v_lop_hoc_chi_nhanh), mở lớp (fn_mo_lop_hoc), đăng ký/hủy/chuyển lớp nguyên tử'}
          </p>
        </div>

        <div className="flex items-center gap-2">
          {!isHlv && (
            <div className="flex rounded-lg border border-slate-200 bg-white p-0.5 text-xs font-semibold">
              <button
                type="button"
                onClick={() => setTab('classes')}
                className={`rounded-md px-3 py-1.5 ${tab === 'classes' ? 'bg-indigo-600 text-white' : 'text-slate-600'}`}
              >
                Lớp học ({classesQuery.data?.data.classes.length ?? 0})
              </button>
              <button
                type="button"
                onClick={() => setTab('sessions')}
                className={`rounded-md px-3 py-1.5 ${tab === 'sessions' ? 'bg-indigo-600 text-white' : 'text-slate-600'}`}
              >
                Buổi học ({classesQuery.data?.data.sessions.length ?? 0})
              </button>
            </div>
          )}

          {!isHlv &&
            (user?.maCN ? (
              <span className="rounded-lg border border-indigo-200 bg-indigo-50 px-3 py-1.5 text-xs font-semibold text-indigo-700">
                {user.maCN}
              </span>
            ) : (
              <select
                value={selectedBranch}
                onChange={(e) => setSelectedBranch(e.target.value)}
                className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold"
              >
                {(classesQuery.data?.data.branches || [{ maCN: 'CN01', tenCN: 'CN01' }]).map((b) => (
                  <option key={b.maCN} value={b.maCN}>
                    {b.maCN} — {b.tenCN}
                  </option>
                ))}
              </select>
            ))}
        </div>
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

      <div className="grid gap-5 lg:grid-cols-12">
        {/* Left: List */}
        <div className={canRegister ? 'lg:col-span-8' : 'lg:col-span-12'}>
          {tab === 'classes' && !isHlv ? (
            <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
              <div className="overflow-x-auto">
                <table className="w-full text-left text-sm">
                  <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                    <tr>
                      <th className="px-4 py-3">Mã / Tên lớp</th>
                      <th className="px-4 py-3">Phòng / CN</th>
                      <th className="px-4 py-3">Sĩ số</th>
                      <th className="px-4 py-3">Thời gian</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {(classesQuery.data?.data.classes || []).map((lop) => (
                      <tr key={lop.maLopHoc} className="hover:bg-slate-50">
                        <td className="px-4 py-3">
                          <div className="font-semibold text-slate-900">{lop.tenLop}</div>
                          <div className="font-mono text-xs text-slate-500">
                            {lop.maLopHoc} · {lop.maDV}
                          </div>
                        </td>
                        <td className="px-4 py-3 font-mono text-xs text-slate-700">
                          {lop.maPhong} ({lop.maCN})
                        </td>
                        <td className="px-4 py-3">
                          <span
                            className={`rounded px-2 py-0.5 font-mono text-xs font-semibold ${
                              lop.soLuongDaDangKy >= lop.soLuongToiDa
                                ? 'bg-red-50 text-red-700'
                                : 'bg-emerald-50 text-emerald-700'
                            }`}
                          >
                            {lop.soLuongDaDangKy} / {lop.soLuongToiDa}
                          </span>
                          <div className="mt-0.5 text-[11px] text-slate-400">Sức chứa: {lop.sucChua}</div>
                        </td>
                        <td className="px-4 py-3 text-xs text-slate-600">
                          {new Date(lop.ngayBatDau).toLocaleDateString('vi-VN')} →{' '}
                          {new Date(lop.ngayKetThuc).toLocaleDateString('vi-VN')}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          ) : (
            <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
              <div className="overflow-x-auto">
                <table className="w-full text-left text-sm">
                  <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                    <tr>
                      <th className="px-4 py-3">Buổi học</th>
                      <th className="px-4 py-3">Lớp / Phòng</th>
                      <th className="px-4 py-3">Ngày &amp; Giờ</th>
                      <th className="px-4 py-3">Trạng thái</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {(classesQuery.data?.data.sessions || []).map((bh) => (
                      <tr key={bh.maBuoiHoc} className="hover:bg-slate-50">
                        <td className="px-4 py-3 font-mono text-xs font-semibold text-slate-900">
                          {bh.maBuoiHoc}
                          {bh.tenHLV && <div className="font-sans font-normal text-slate-500">{bh.tenHLV}</div>}
                        </td>
                        <td className="px-4 py-3 text-xs">
                          <div className="font-semibold text-slate-900">{bh.tenLop}</div>
                          <div className="font-mono text-slate-500">
                            {bh.tenPhong || bh.maPhong} {bh.maCN ? `(${bh.maCN})` : ''}
                          </div>
                        </td>
                        <td className="px-4 py-3 font-mono text-xs text-slate-700">
                          <div>{new Date(bh.ngayHoc).toLocaleDateString('vi-VN')}</div>
                          <div className="text-slate-500">
                            {bh.gioBatDau.slice(0, 5)} – {bh.gioKetThuc.slice(0, 5)}
                          </div>
                        </td>
                        <td className="px-4 py-3">
                          <span className="rounded bg-slate-100 px-2 py-0.5 text-xs font-semibold text-slate-700">
                            {bh.trangThai}
                          </span>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}
        </div>

        {/* Right: Actions */}
        {canRegister && (
          <div className="space-y-4 lg:col-span-4">
            {/* Register into class */}
            <form
              onSubmit={(e) => {
                e.preventDefault();
                if (!selectedLop || !selectedGoi) return;
                registerMut.mutate({ maLopHoc: selectedLop, maGoiDaMua: selectedGoi });
              }}
              className="space-y-3 rounded-xl border border-slate-200 bg-white p-4"
            >
              <div className="flex items-center gap-2 border-b border-slate-100 pb-2 text-sm font-bold text-slate-900">
                <UserPlus className="h-4 w-4 text-indigo-600" />
                Đăng ký Hội viên vào Lớp
              </div>

              <input
                type="text"
                value={memberKeyword}
                onChange={(e) => setMemberKeyword(e.target.value)}
                placeholder="Tìm hội viên (Mã HV, Tên, SĐT)..."
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
              />
              {memberSearchQuery.data?.data.items && !selectedMember && (
                <div className="max-h-32 divide-y divide-slate-100 overflow-y-auto rounded-lg border border-slate-200">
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
                      <span>{hv.tenHV}</span>
                      <span className="font-mono text-slate-400">{hv.maHV}</span>
                    </button>
                  ))}
                </div>
              )}
              {selectedMember && (
                <div className="flex items-center justify-between rounded bg-indigo-50 px-3 py-1.5 text-xs">
                  <span className="font-semibold text-indigo-900">
                    {selectedMember.tenHV} ({selectedMember.maHV})
                  </span>
                  <button type="button" onClick={() => setSelectedMember(null)} className="text-indigo-700 underline">
                    Đổi
                  </button>
                </div>
              )}

              <select
                value={selectedGoi}
                onChange={(e) => setSelectedGoi(e.target.value)}
                required
                disabled={!selectedMember}
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
              >
                <option value="">-- Chọn gói Lớp cố định --</option>
                {(memberPkgsQuery.data?.data || []).map((p) => (
                  <option key={p.maGoiDaMua} value={p.maGoiDaMua} disabled={p.trangThai !== 'Đang dùng'}>
                    {p.maGoiDaMua} · {p.tenSPDV} ({p.trangThai})
                  </option>
                ))}
              </select>

              <select
                value={selectedLop}
                onChange={(e) => setSelectedLop(e.target.value)}
                required
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
              >
                <option value="">-- Chọn lớp học --</option>
                {(classesQuery.data?.data.classes || []).map((lop) => (
                  <option key={lop.maLopHoc} value={lop.maLopHoc}>
                    {lop.maLopHoc} · {lop.tenLop} ({lop.soLuongDaDangKy}/{lop.soLuongToiDa})
                  </option>
                ))}
              </select>

              <button
                type="submit"
                disabled={!selectedGoi || !selectedLop || registerMut.isPending}
                className="flex w-full items-center justify-center gap-1.5 rounded-lg bg-indigo-600 px-3 py-2 text-xs font-bold text-white hover:bg-indigo-700 disabled:opacity-40"
              >
                <Plus className="h-3.5 w-3.5" />
                Đăng ký lớp (fn_dang_ky_lop)
              </button>
            </form>

            {/* Cancel / Transfer Registration */}
            <div className="space-y-3 rounded-xl border border-slate-200 bg-white p-4">
              <div className="flex items-center gap-2 border-b border-slate-100 pb-2 text-sm font-bold text-slate-900">
                <ArrowRightLeft className="h-4 w-4 text-amber-600" />
                Hủy / Chuyển lớp theo Mã ĐK
              </div>
              <input
                type="text"
                value={maDangKyInput}
                onChange={(e) => setMaDangKyInput(e.target.value)}
                placeholder="Nhập Mã đăng ký (VD: DK008001)"
                className="w-full rounded-lg border border-slate-300 px-3 py-2 font-mono text-xs"
              />
              <select
                value={targetLopMoi}
                onChange={(e) => setTargetLopMoi(e.target.value)}
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
              >
                <option value="">-- Chọn lớp mới (nếu chuyển lớp) --</option>
                {(classesQuery.data?.data.classes || []).map((lop) => (
                  <option key={lop.maLopHoc} value={lop.maLopHoc}>
                    {lop.maLopHoc} · {lop.tenLop}
                  </option>
                ))}
              </select>
              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  disabled={!maDangKyInput.trim() || !targetLopMoi || transferMut.isPending}
                  onClick={() =>
                    transferMut.mutate({ maDangKy: maDangKyInput.trim(), maLopHocMoi: targetLopMoi })
                  }
                  className="inline-flex items-center justify-center gap-1 rounded-lg bg-amber-600 px-3 py-2 text-xs font-semibold text-white hover:bg-amber-700 disabled:opacity-40"
                >
                  <ArrowRightLeft className="h-3.5 w-3.5" />
                  Chuyển lớp
                </button>
                <button
                  type="button"
                  disabled={!maDangKyInput.trim() || cancelMut.isPending}
                  onClick={() => cancelMut.mutate(maDangKyInput.trim())}
                  className="inline-flex items-center justify-center gap-1 rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-xs font-semibold text-red-700 hover:bg-red-100 disabled:opacity-40"
                >
                  <XCircle className="h-3.5 w-3.5" />
                  Hủy chỗ
                </button>
              </div>
            </div>

            {/* Open Class (QLT / QLCN only) */}
            {canOpenClass && (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  createClassMut.mutate({
                    tenLop,
                    maPhong,
                    maDV,
                    soLuongToiDa,
                    ngayBatDau,
                    ngayKetThuc,
                  });
                }}
                className="space-y-3 rounded-xl border border-slate-200 bg-white p-4"
              >
                <div className="flex items-center gap-2 border-b border-slate-100 pb-2 text-sm font-bold text-slate-900">
                  <Dumbbell className="h-4 w-4 text-emerald-600" />
                  Mở Lớp học mới (fn_mo_lop_hoc)
                </div>
                <input
                  type="text"
                  required
                  value={tenLop}
                  onChange={(e) => setTenLop(e.target.value)}
                  placeholder="Tên lớp (VD: Yoga Sáng T2-4-6)"
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
                />
                <select
                  value={maPhong}
                  onChange={(e) => setMaPhong(e.target.value)}
                  required
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
                >
                  <option value="">-- Chọn phòng tập --</option>
                  {(classesQuery.data?.data.rooms || []).map((r) => (
                    <option key={r.maPhong} value={r.maPhong}>
                      {r.maPhong} · {r.tenPhong} (Sức chứa {r.sucChua})
                    </option>
                  ))}
                </select>
                <select
                  value={maDV}
                  onChange={(e) => setMaDV(e.target.value)}
                  required
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
                >
                  <option value="">-- Chọn gói lớp cố định --</option>
                  {(classesQuery.data?.data.classServices || []).map((s) => (
                    <option key={s.maSPDV} value={s.maSPDV}>
                      {s.maSPDV} · {s.tenSPDV}
                    </option>
                  ))}
                </select>
                <div className="grid grid-cols-3 gap-2">
                  <input
                    type="number"
                    min={1}
                    value={soLuongToiDa}
                    onChange={(e) => setSoLuongToiDa(Number(e.target.value))}
                    className="rounded-lg border border-slate-300 px-2.5 py-2 text-xs"
                    title="Sĩ số tối đa"
                  />
                  <input
                    type="date"
                    value={ngayBatDau}
                    onChange={(e) => setNgayBatDau(e.target.value)}
                    className="rounded-lg border border-slate-300 px-2 py-2 text-xs"
                  />
                  <input
                    type="date"
                    value={ngayKetThuc}
                    onChange={(e) => setNgayKetThuc(e.target.value)}
                    className="rounded-lg border border-slate-300 px-2 py-2 text-xs"
                  />
                </div>
                <button
                  type="submit"
                  disabled={createClassMut.isPending}
                  className="flex w-full items-center justify-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-2 text-xs font-bold text-white hover:bg-emerald-700 disabled:opacity-40"
                >
                  <Calendar className="h-3.5 w-3.5" />
                  Mở lớp mới
                </button>
              </form>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
