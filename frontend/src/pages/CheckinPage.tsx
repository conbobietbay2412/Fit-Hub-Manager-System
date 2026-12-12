import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  Camera,
  CameraOff,
  CheckCircle2,
  Clock,
  LogIn,
  LogOut,
  QrCode,
  RefreshCw,
  Search,
  UserCheck,
} from 'lucide-react';
import React, { useEffect, useRef, useState } from 'react';
import {
  fetchActiveCheckins,
  fetchBranches,
  fetchCheckinHistory,
  lookupMemberForCheckin,
  LookupCheckinResponse,
  submitCheckin,
  submitCheckout,
} from '../api/checkin';
import { activateMemberPackage } from '../api/members';
import { useAuth } from '../stores/auth-context';

interface BarcodeDetectorLike {
  detect(source: HTMLVideoElement): Promise<Array<{ rawValue: string }>>;
}

declare global {
  interface Window {
    BarcodeDetector?: new (options?: { formats: string[] }) => BarcodeDetectorLike;
  }
}

function formatDateTime(value: string | null | undefined) {
  if (!value) return '—';
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return value;
  return d.toLocaleString('vi-VN');
}

export function CheckinPage() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const inputRef = useRef<HTMLInputElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const streamRef = useRef<MediaStream | null>(null);

  const [qrInput, setQrInput] = useState('');
  const [selectedBranch, setSelectedBranch] = useState<string>(user?.maCN || 'CN01');
  const [mode, setMode] = useState<'QR_GATE' | 'COUNTER'>('QR_GATE');
  const [gateName, setGateName] = useState('Cổng QR 01');

  const [lookupResult, setLookupResult] = useState<LookupCheckinResponse | null>(null);
  const [lookupTimeMs, setLookupTimeMs] = useState<number | null>(null);
  const [selectedGoi, setSelectedGoi] = useState<string>('');
  const [selectedPt, setSelectedPt] = useState<string>('');
  const [selectedBuoiHoc, setSelectedBuoiHoc] = useState<string>('');

  const [feedback, setFeedback] = useState<{ type: 'success' | 'error'; text: string } | null>(null);
  const [rightTab, setRightTab] = useState<'active' | 'history'>('active');

  const [cameraActive, setCameraActive] = useState(false);
  const [cameraError, setCameraError] = useState<string | null>(null);

  const branchesQuery = useQuery({
    queryKey: ['checkin-branches'],
    queryFn: fetchBranches,
    enabled: !user?.maCN,
  });

  const activeQuery = useQuery({
    queryKey: ['checkin-active', selectedBranch],
    queryFn: () => fetchActiveCheckins(user?.maCN || selectedBranch),
  });

  const historyQuery = useQuery({
    queryKey: ['checkin-history', selectedBranch],
    queryFn: () => fetchCheckinHistory(user?.maCN || selectedBranch),
    enabled: rightTab === 'history',
  });

  useEffect(() => {
    inputRef.current?.focus();
  }, []);

  const stopCamera = () => {
    if (streamRef.current) {
      streamRef.current.getTracks().forEach((t) => t.stop());
      streamRef.current = null;
    }
    setCameraActive(false);
  };

  useEffect(() => {
    return () => {
      if (streamRef.current) {
        streamRef.current.getTracks().forEach((t) => t.stop());
      }
    };
  }, []);

  const lookupMutation = useMutation({
    mutationFn: (q: string) => lookupMemberForCheckin(q),
    onSuccess: (res) => {
      setFeedback(null);
      setLookupResult(res.data);
      setLookupTimeMs(res.meta?.executionTimeMs ?? null);
      const firstActive = res.data.packages.find((p) => p.trangThai === 'Đang dùng');
      setSelectedGoi(firstActive?.maGoiDaMua || '');
      setSelectedPt(res.data.todayPtAppointments[0]?.maLichHen || '');
      setSelectedBuoiHoc(res.data.todayClassSessions[0]?.maBuoiHoc || '');
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setLookupResult(null);
      setFeedback({
        type: 'error',
        text: axiosErr.response?.data?.error?.message || 'Không tìm thấy hội viên.',
      });
    },
  });

  const checkinMutation = useMutation({
    mutationFn: submitCheckin,
    onSuccess: (res) => {
      const remain =
        res.data.soBuoiConLai === null ? 'Không giới hạn buổi' : `Còn ${res.data.soBuoiConLai} buổi (${res.data.trangThaiGoi})`;
      setFeedback({
        type: 'success',
        text: `Check-in thành công: ${res.data.maCheckIn} · ${remain} (${res.meta?.executionTimeMs ?? 0} ms).`,
      });
      if (lookupResult?.member.maHV) {
        lookupMutation.mutate(lookupResult.member.maHV);
      }
      void queryClient.invalidateQueries({ queryKey: ['checkin-active'] });
      void queryClient.invalidateQueries({ queryKey: ['checkin-history'] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string; pgCode?: string } } } };
      const pgCode = axiosErr.response?.data?.error?.pgCode;
      setFeedback({
        type: 'error',
        text: `${pgCode ? `[${pgCode}] ` : ''}${axiosErr.response?.data?.error?.message || 'Check-in thất bại.'}`,
      });
    },
  });

  const checkoutMutation = useMutation({
    mutationFn: submitCheckout,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Check-out thành công lượt ${res.data.maCheckIn} lúc ${formatDateTime(res.data.thoiGianRa)}.`,
      });
      if (lookupResult?.member.maHV) {
        lookupMutation.mutate(lookupResult.member.maHV);
      }
      void queryClient.invalidateQueries({ queryKey: ['checkin-active'] });
      void queryClient.invalidateQueries({ queryKey: ['checkin-history'] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setFeedback({
        type: 'error',
        text: axiosErr.response?.data?.error?.message || 'Check-out thất bại.',
      });
    },
  });

  const activateMutation = useMutation({
    mutationFn: (maGoiDaMua: string) => activateMemberPackage(maGoiDaMua),
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã kích hoạt gói ${res.data.maGoiDaMua}. Sẵn sàng Check-in.`,
      });
      if (lookupResult?.member.maHV) {
        lookupMutation.mutate(lookupResult.member.maHV);
      }
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string } } } };
      setFeedback({
        type: 'error',
        text: axiosErr.response?.data?.error?.message || 'Không thể kích hoạt gói.',
      });
    },
  });

  const startCamera = async () => {
    setCameraError(null);
    if (!navigator.mediaDevices?.getUserMedia) {
      setCameraError('Trình duyệt không hỗ trợ truy cập Camera.');
      return;
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } });
      streamRef.current = stream;
      setCameraActive(true);
      requestAnimationFrame(() => {
        if (videoRef.current) {
          videoRef.current.srcObject = stream;
          void videoRef.current.play();
        }
      });

      if (!window.BarcodeDetector) {
        setCameraError('Trình duyệt không hỗ trợ BarcodeDetector API — vui lòng dùng máy quét USB hoặc nhập tay.');
        return;
      }

      const detector = new window.BarcodeDetector({ formats: ['qr_code'] });
      const scanLoop = async () => {
        if (!streamRef.current || !videoRef.current) return;
        try {
          const codes = await detector.detect(videoRef.current);
          if (codes.length > 0 && codes[0].rawValue) {
            const val = codes[0].rawValue;
            setQrInput(val);
            stopCamera();
            lookupMutation.mutate(val);
            return;
          }
        } catch {
          // Bỏ qua lỗi frame chưa sẵn sàng
        }
        if (streamRef.current) {
          setTimeout(() => void scanLoop(), 300);
        }
      };
      setTimeout(() => void scanLoop(), 500);
    } catch {
      setCameraError('Không thể mở Camera (kiểm tra quyền truy cập hoặc thiết bị).');
    }
  };

  const handleLookupSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!qrInput.trim()) return;
    lookupMutation.mutate(qrInput.trim());
  };

  const selectedPkgObj = lookupResult?.packages.find((p) => p.maGoiDaMua === selectedGoi);

  const handleCheckin = () => {
    if (!lookupResult || !selectedGoi) return;
    checkinMutation.mutate({
      maHVHoacSdt: lookupResult.member.maHV,
      maCN: user?.maCN || selectedBranch,
      maGoiDaMua: selectedGoi,
      mode,
      cuaKiemSoat: mode === 'QR_GATE' ? gateName : undefined,
      maLichHenPT: selectedPkgObj?.hinhThucSuDung === 'Kèm PT 1:1' ? selectedPt || null : null,
      maBuoiHoc: selectedPkgObj?.hinhThucSuDung === 'Lớp cố định' ? selectedBuoiHoc || null : null,
    });
  };

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Quầy Check-in Nhanh QR (QT02)</h1>
          <p className="mt-1 text-xs text-slate-500">
            Gọi nguyên tử <code className="font-mono">fn_checkin</code> / <code className="font-mono">fn_checkout</code> trên bảng phân vùng <code className="font-mono">CheckIn</code> &amp; đồng bộ <code className="font-mono">LanCheckInCuoi</code>
          </p>
        </div>

        {/* Branch Selector for QLT or fixed badge */}
        <div className="flex items-center gap-2">
          {user?.maCN ? (
            <span className="rounded-lg border border-indigo-200 bg-indigo-50 px-3 py-1.5 text-xs font-semibold text-indigo-700">
              Chi nhánh: {user.maCN}
            </span>
          ) : (
            <select
              value={selectedBranch}
              onChange={(e) => setSelectedBranch(e.target.value)}
              className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold text-slate-700 focus:border-indigo-500 focus:outline-none"
            >
              {(branchesQuery.data?.data || [{ maCN: 'CN01', tenCN: 'Chi nhánh 01' }]).map((cn) => (
                <option key={cn.maCN} value={cn.maCN}>
                  {cn.maCN} — {cn.tenCN}
                </option>
              ))}
            </select>
          )}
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
        {/* Left: QR Scanner + Member Verification + Action */}
        <div className="space-y-4 lg:col-span-7">
          <div className="rounded-xl border border-slate-200 bg-white p-5">
            <form onSubmit={handleLookupSubmit} className="space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <label className="text-xs font-bold uppercase tracking-wide text-slate-600">
                  Quét mã QR / Nhập Mã HV hoặc SĐT
                </label>
                <button
                  type="button"
                  onClick={() => (cameraActive ? stopCamera() : void startCamera())}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-slate-300 px-3 py-1 text-xs font-medium text-slate-700 hover:bg-slate-50"
                >
                  {cameraActive ? <CameraOff className="h-3.5 w-3.5" /> : <Camera className="h-3.5 w-3.5" />}
                  {cameraActive ? 'Tắt Camera' : 'Quét bằng Camera'}
                </button>
              </div>

              <div className="flex gap-2">
                <div className="relative flex-1">
                  <QrCode className="pointer-events-none absolute left-3 top-2.5 h-4 w-4 text-slate-400" />
                  <input
                    ref={inputRef}
                    type="text"
                    value={qrInput}
                    onChange={(e) => setQrInput(e.target.value)}
                    placeholder='VD: HV00001, 09..., FITLIFE:HV00157 hoặc {"maHV":"HV00001"}'
                    className="w-full rounded-lg border border-slate-300 py-2 pl-9 pr-3 text-sm focus:border-indigo-500 focus:outline-none"
                  />
                </div>
                <button
                  type="submit"
                  disabled={lookupMutation.isPending}
                  className="inline-flex items-center gap-1.5 rounded-lg bg-indigo-600 px-4 py-2 text-sm font-semibold text-white hover:bg-indigo-700 disabled:opacity-50"
                >
                  <Search className="h-4 w-4" />
                  Kiểm tra
                </button>
              </div>

              {/* Quick test chips */}
              <div className="flex flex-wrap items-center gap-2 text-xs">
                <span className="text-slate-400">Mã test nhanh:</span>
                {['HV00001', 'HV00157', 'FITLIFE:HV00010', '{"maHV":"HV00025"}'].map((sample) => (
                  <button
                    key={sample}
                    type="button"
                    onClick={() => {
                      setQrInput(sample);
                      lookupMutation.mutate(sample);
                    }}
                    className="rounded border border-slate-200 bg-slate-50 px-2 py-0.5 font-mono text-[11px] text-slate-600 hover:border-indigo-300 hover:bg-indigo-50"
                  >
                    {sample}
                  </button>
                ))}
              </div>
            </form>

            {cameraError && (
              <div className="mt-3 rounded-lg border border-amber-200 bg-amber-50 px-3 py-2 text-xs text-amber-800">
                {cameraError}
              </div>
            )}

            {cameraActive && (
              <div className="mt-3 overflow-hidden rounded-xl border border-slate-200 bg-black">
                <video ref={videoRef} className="h-56 w-full object-cover" muted playsInline />
              </div>
            )}
          </div>

          {/* Lookup Result Card */}
          {lookupResult && (
            <div className="space-y-4 rounded-xl border border-slate-200 bg-white p-5">
              <div className="flex flex-wrap items-start justify-between gap-3 border-b border-slate-100 pb-4">
                <div>
                  <div className="flex items-center gap-2">
                    <h2 className="text-lg font-bold text-slate-900">{lookupResult.member.tenHV}</h2>
                    <span className="rounded bg-indigo-50 px-2 py-0.5 text-xs font-semibold text-indigo-700">
                      {lookupResult.member.tenHang}
                    </span>
                  </div>
                  <div className="mt-1 font-mono text-xs text-slate-500">
                    {lookupResult.member.maHV} · {lookupResult.member.soDienThoai} · Điểm: {lookupResult.member.tongDiem}
                  </div>
                  <div className="mt-1 text-xs text-slate-500">
                    Check-in gần nhất: <span className="font-medium text-slate-700">{formatDateTime(lookupResult.member.lanCheckInCuoi)}</span>
                  </div>
                </div>
                {lookupTimeMs !== null && (
                  <span className="font-mono text-xs text-emerald-600">Tra cứu: {lookupTimeMs} ms</span>
                )}
              </div>

              {/* Open Check-in Alert */}
              {lookupResult.openCheckIn && (
                <div className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-xs text-amber-900">
                  <div>
                    <span className="font-semibold">Đang trong phòng tập:</span> Lượt{' '}
                    <code className="font-mono font-bold">{lookupResult.openCheckIn.maCheckIn}</code> tại{' '}
                    {lookupResult.openCheckIn.maCN} (vào lúc {formatDateTime(lookupResult.openCheckIn.thoiGianVao)})
                  </div>
                  <button
                    type="button"
                    disabled={checkoutMutation.isPending}
                    onClick={() => checkoutMutation.mutate(lookupResult.openCheckIn!.maCheckIn)}
                    className="inline-flex items-center gap-1 rounded-lg bg-amber-600 px-3 py-1.5 font-semibold text-white hover:bg-amber-700 disabled:opacity-50"
                  >
                    <LogOut className="h-3.5 w-3.5" />
                    Check-out ngay
                  </button>
                </div>
              )}

              {/* Check-in Mode */}
              <div className="grid gap-3 sm:grid-cols-2">
                <div>
                  <label className="mb-1 block text-xs font-semibold text-slate-600">Luồng kiểm soát</label>
                  <select
                    value={mode}
                    onChange={(e) => setMode(e.target.value as 'QR_GATE' | 'COUNTER')}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                  >
                    <option value="QR_GATE">Cổng QR tự động (MaLeTan = NULL)</option>
                    <option value="COUNTER">Tại quầy Lễ tân ({user?.maNV})</option>
                  </select>
                </div>
                {mode === 'QR_GATE' && (
                  <div>
                    <label className="mb-1 block text-xs font-semibold text-slate-600">Tên cửa kiểm soát</label>
                    <input
                      type="text"
                      value={gateName}
                      onChange={(e) => setGateName(e.target.value)}
                      className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
                    />
                  </div>
                )}
              </div>

              {/* Packages */}
              <div>
                <label className="mb-2 block text-xs font-bold uppercase tracking-wide text-slate-600">
                  Chọn gói tập sử dụng ({lookupResult.packages.length})
                </label>
                {lookupResult.packages.length === 0 ? (
                  <div className="rounded-lg border border-dashed border-slate-300 p-4 text-center text-xs text-slate-500">
                    Hội viên không có gói nào đang dùng hoặc chờ kích hoạt.
                  </div>
                ) : (
                  <div className="space-y-2">
                    {lookupResult.packages.map((pkg) => {
                      const isUsable = pkg.trangThai === 'Đang dùng';
                      return (
                        <label
                          key={pkg.maGoiDaMua}
                          className={`flex cursor-pointer items-center justify-between gap-3 rounded-lg border p-3 text-xs transition-colors ${
                            selectedGoi === pkg.maGoiDaMua
                              ? 'border-indigo-500 bg-indigo-50/50'
                              : 'border-slate-200 hover:bg-slate-50'
                          }`}
                        >
                          <div className="flex items-start gap-2.5">
                            <input
                              type="radio"
                              name="selectedGoi"
                              disabled={!isUsable}
                              checked={selectedGoi === pkg.maGoiDaMua}
                              onChange={() => setSelectedGoi(pkg.maGoiDaMua)}
                              className="mt-0.5"
                            />
                            <div>
                              <div className="font-semibold text-slate-900">{pkg.tenSPDV}</div>
                              <div className="font-mono text-[11px] text-slate-500">
                                {pkg.maGoiDaMua} · {pkg.hinhThucSuDung} · HSD:{' '}
                                {pkg.ngayHetHan ? new Date(pkg.ngayHetHan).toLocaleDateString('vi-VN') : '—'}
                              </div>
                            </div>
                          </div>

                          <div className="text-right">
                            {isUsable ? (
                              <span className="rounded bg-emerald-100 px-2 py-0.5 font-semibold text-emerald-800">
                                {pkg.soBuoiConLai === null ? 'Không giới hạn' : `Còn ${pkg.soBuoiConLai} buổi`}
                              </span>
                            ) : (
                              <button
                                type="button"
                                onClick={(e) => {
                                  e.preventDefault();
                                  activateMutation.mutate(pkg.maGoiDaMua);
                                }}
                                className="rounded bg-amber-600 px-2.5 py-1 font-semibold text-white hover:bg-amber-700"
                              >
                                Kích hoạt
                              </button>
                            )}
                          </div>
                        </label>
                      );
                    })}
                  </div>
                )}
              </div>

              {/* Conditional PT / Class selector */}
              {selectedPkgObj?.hinhThucSuDung === 'Kèm PT 1:1' && (
                <div>
                  <label className="mb-1 block text-xs font-semibold text-slate-700">
                    Lịch hẹn PT hôm nay (bắt buộc cho gói PT 1:1)
                  </label>
                  <select
                    value={selectedPt}
                    onChange={(e) => setSelectedPt(e.target.value)}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
                  >
                    <option value="">-- Chọn lịch PT --</option>
                    {lookupResult.todayPtAppointments.map((pt) => (
                      <option key={pt.maLichHen} value={pt.maLichHen}>
                        {pt.maLichHen} · PT {pt.maPT} ({pt.batDau} - {pt.ketThuc})
                      </option>
                    ))}
                  </select>
                </div>
              )}

              {selectedPkgObj?.hinhThucSuDung === 'Lớp cố định' && (
                <div>
                  <label className="mb-1 block text-xs font-semibold text-slate-700">
                    Buổi học hôm nay (bắt buộc cho gói Lớp cố định)
                  </label>
                  <select
                    value={selectedBuoiHoc}
                    onChange={(e) => setSelectedBuoiHoc(e.target.value)}
                    className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
                  >
                    <option value="">-- Chọn buổi học --</option>
                    {lookupResult.todayClassSessions.map((bh) => (
                      <option key={bh.maBuoiHoc} value={bh.maBuoiHoc}>
                        {bh.tenLop} ({bh.gioBatDau} - {bh.gioKetThuc}, {bh.tenPhong})
                      </option>
                    ))}
                  </select>
                </div>
              )}

              <button
                type="button"
                disabled={!selectedGoi || checkinMutation.isPending}
                onClick={handleCheckin}
                className="flex w-full items-center justify-center gap-2 rounded-xl bg-emerald-600 px-4 py-3 text-sm font-bold text-white hover:bg-emerald-700 disabled:opacity-50"
              >
                <LogIn className="h-4 w-4" />
                {checkinMutation.isPending ? 'Đang ghi nhận Check-in...' : 'Xác nhận Check-in 1 chạm'}
              </button>
            </div>
          )}
        </div>

        {/* Right: Active in Gym & Recent History */}
        <div className="rounded-xl border border-slate-200 bg-white p-5 lg:col-span-5">
          <div className="mb-4 flex items-center justify-between border-b border-slate-100 pb-3">
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => setRightTab('active')}
                className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold ${
                  rightTab === 'active' ? 'bg-indigo-50 text-indigo-700' : 'text-slate-600 hover:bg-slate-100'
                }`}
              >
                <UserCheck className="h-3.5 w-3.5" />
                Đang tập ({activeQuery.data?.data.length ?? 0})
              </button>
              <button
                type="button"
                onClick={() => setRightTab('history')}
                className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-semibold ${
                  rightTab === 'history' ? 'bg-indigo-50 text-indigo-700' : 'text-slate-600 hover:bg-slate-100'
                }`}
              >
                <Clock className="h-3.5 w-3.5" />
                Lịch sử gần đây
              </button>
            </div>

            <button
              type="button"
              onClick={() => {
                void activeQuery.refetch();
                if (rightTab === 'history') void historyQuery.refetch();
              }}
              className="rounded-lg p-1.5 text-slate-400 hover:bg-slate-100 hover:text-slate-700"
              title="Làm mới"
            >
              <RefreshCw className="h-4 w-4" />
            </button>
          </div>

          {rightTab === 'active' ? (
            activeQuery.isLoading ? (
              <p className="py-8 text-center text-xs text-slate-400">Đang tải danh sách đang tập...</p>
            ) : activeQuery.data?.data.length === 0 ? (
              <p className="py-8 text-center text-xs text-slate-400">Hiện chưa có hội viên nào đang mở lượt check-in.</p>
            ) : (
              <div className="max-h-[540px] space-y-2.5 overflow-y-auto pr-1">
                {activeQuery.data?.data.map((item) => (
                  <div
                    key={item.maCheckIn}
                    className="flex items-center justify-between gap-3 rounded-lg border border-slate-200 p-3 text-xs"
                  >
                    <div className="min-w-0">
                      <div className="truncate font-semibold text-slate-900">{item.tenHV}</div>
                      <div className="font-mono text-[11px] text-slate-500">
                        {item.maCheckIn} · {item.maHV} · {item.maCN}
                      </div>
                      <div className="mt-0.5 text-[11px] text-slate-500">
                        Vào: {formatDateTime(item.thoiGianVao)} ({item.cuaKiemSoat || `Quầy ${item.maLeTan}`})
                      </div>
                    </div>
                    <button
                      type="button"
                      disabled={checkoutMutation.isPending}
                      onClick={() => checkoutMutation.mutate(item.maCheckIn)}
                      className="shrink-0 rounded-lg border border-amber-300 bg-amber-50 px-2.5 py-1.5 text-[11px] font-semibold text-amber-800 hover:bg-amber-100"
                    >
                      Check-out
                    </button>
                  </div>
                ))}
              </div>
            )
          ) : historyQuery.isLoading ? (
            <p className="py-8 text-center text-xs text-slate-400">Đang tải lịch sử...</p>
          ) : (
            <div className="max-h-[540px] space-y-2.5 overflow-y-auto pr-1">
              {historyQuery.data?.data.map((item) => (
                <div key={item.maCheckIn} className="rounded-lg border border-slate-100 p-3 text-xs">
                  <div className="flex items-center justify-between">
                    <span className="font-semibold text-slate-900">{item.tenHV}</span>
                    <span className="font-mono text-[11px] text-slate-500">{item.maCN}</span>
                  </div>
                  <div className="mt-1 font-mono text-[11px] text-slate-500">
                    {item.maCheckIn} · Gói {item.maGoiDaMua}
                  </div>
                  <div className="mt-1 flex justify-between text-[11px] text-slate-600">
                    <span>Vào: {formatDateTime(item.thoiGianVao)}</span>
                    <span>Ra: {item.thoiGianRa ? formatDateTime(item.thoiGianRa) : 'Đang tập'}</span>
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
