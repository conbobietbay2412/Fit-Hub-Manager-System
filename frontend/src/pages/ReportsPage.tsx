import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  BarChart3,
  Clock,
  DollarSign,
  Dumbbell,
  RefreshCw,
  TrendingUp,
} from 'lucide-react';
import { useMemo, useState } from 'react';
import {
  Area,
  AreaChart,
  Bar,
  BarChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { fetchReportsOverview, refreshMaterializedViews } from '../api/reports';
import { useAuth } from '../stores/auth-context';

function formatVndShort(val: string | number | null | undefined) {
  const num = Number(val || 0);
  if (num >= 1_000_000_000) return `${(num / 1_000_000_000).toFixed(2)} tỷ`;
  if (num >= 1_000_000) return `${(num / 1_000_000).toFixed(1)} tr`;
  return `${num.toLocaleString('vi-VN')} ₫`;
}

export function ReportsPage() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const isQlt = user?.roleGroup === 'QLT';

  const [selectedBranch, setSelectedBranch] = useState(user?.maCN || '');
  const [fromDate, setFromDate] = useState('2025-01-01');
  const [toDate, setToDate] = useState('2026-12-31');
  const [refreshMsg, setRefreshMsg] = useState<string | null>(null);

  const reportsQuery = useQuery({
    queryKey: ['reports-overview', selectedBranch, fromDate, toDate],
    queryFn: () =>
      fetchReportsOverview({
        maCN: user?.maCN || selectedBranch || undefined,
        from: fromDate,
        to: toDate,
      }),
  });

  const refreshMut = useMutation({
    mutationFn: () => refreshMaterializedViews(),
    onSuccess: (res) => {
      const summary = res.data.map((r) => `${r.mv} (${r.soDong} dòng, ${r.thoiGianMs}ms)`).join(' · ');
      setRefreshMsg(`Đã làm mới đồng bộ 4 Materialized Views (CONCURRENTLY): ${summary}`);
      void queryClient.invalidateQueries({ queryKey: ['reports-overview'] });
    },
  });

  const branchChartData = useMemo(
    () =>
      (reportsQuery.data?.data.revenueByBranch || []).map((b) => ({
        maCN: b.maCN,
        thucThuTrieu: Math.round(Number(b.doanhThuThucThu) / 1_000_000),
        giamGiaTrieu: Math.round(Number(b.tongGiamGia) / 1_000_000),
      })),
    [reportsQuery.data]
  );

  const hourlyChartData = useMemo(
    () =>
      (reportsQuery.data?.data.hourlyTraffic || []).map((h) => ({
        gio: `${h.khungGio}h`,
        soLuot: Number(h.soLuot),
      })),
    [reportsQuery.data]
  );

  const monthlyChartData = useMemo(
    () =>
      (reportsQuery.data?.data.revenueByMonth || []).map((m) => ({
        thang: m.thang,
        thucThuTrieu: Math.round(Number(m.doanhThuThucThu) / 1_000_000),
      })),
    [reportsQuery.data]
  );

  const kpi = reportsQuery.data?.data.kpi;

  return (
    <div className="space-y-6">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Trung tâm Báo cáo OLAP (QT10)</h1>
          <p className="mt-1 text-xs text-slate-500">
            Đọc trực tiếp từ 4 Materialized Views (<code className="font-mono">v_bc_kb5..v_bc_kb8</code>) &amp;{' '}
            <code className="font-mono">v_churn_canh_bao</code> (tối ưu <code className="font-mono">LanCheckInCuoi</code>)
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {isQlt && (
            <select
              value={selectedBranch}
              onChange={(e) => setSelectedBranch(e.target.value)}
              className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold"
            >
              <option value="">Toàn chuỗi (12 CN)</option>
              {(reportsQuery.data?.data.branches || []).map((b) => (
                <option key={b.maCN} value={b.maCN}>
                  {b.maCN} — {b.tenCN}
                </option>
              ))}
            </select>
          )}
          <input
            type="date"
            value={fromDate}
            onChange={(e) => setFromDate(e.target.value)}
            className="rounded-lg border border-slate-300 bg-white px-2.5 py-1.5 text-xs"
          />
          <input
            type="date"
            value={toDate}
            onChange={(e) => setToDate(e.target.value)}
            className="rounded-lg border border-slate-300 bg-white px-2.5 py-1.5 text-xs"
          />
          <button
            type="button"
            disabled={refreshMut.isPending}
            onClick={() => refreshMut.mutate()}
            className="inline-flex items-center gap-1.5 rounded-lg bg-indigo-600 px-3.5 py-1.5 text-xs font-semibold text-white hover:bg-indigo-700 disabled:opacity-50"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${refreshMut.isPending ? 'animate-spin' : ''}`} />
            {refreshMut.isPending ? 'Đang làm mới MV...' : 'Làm mới số liệu'}
          </button>
        </div>
      </div>

      {refreshMsg && (
        <div className="rounded-xl border border-emerald-200 bg-emerald-50 px-4 py-2.5 text-xs text-emerald-800">
          {refreshMsg}
        </div>
      )}

      {/* KPI Cards */}
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <div className="rounded-xl border border-slate-200 bg-white p-4">
          <div className="flex items-center justify-between text-xs font-semibold text-slate-500">
            <span>Doanh thu thực thu (KB6)</span>
            <DollarSign className="h-4 w-4 text-emerald-600" />
          </div>
          <div className="mt-2 text-2xl font-bold text-slate-900">
            {formatVndShort(kpi?.doanhThuThucThu)}
          </div>
          <div className="mt-1 text-xs text-slate-500">
            {Number(kpi?.tongHoaDon || 0).toLocaleString('vi-VN')} hóa đơn thành công
          </div>
        </div>

        <div className="rounded-xl border border-slate-200 bg-white p-4">
          <div className="flex items-center justify-between text-xs font-semibold text-slate-500">
            <span>Tổng giảm giá khuyến mãi</span>
            <TrendingUp className="h-4 w-4 text-indigo-600" />
          </div>
          <div className="mt-2 text-2xl font-bold text-slate-900">{formatVndShort(kpi?.tongGiamGia)}</div>
          <div className="mt-1 text-xs text-slate-500">Gốc: {formatVndShort(kpi?.tongGoc)}</div>
        </div>

        <div className="rounded-xl border border-slate-200 bg-white p-4">
          <div className="flex items-center justify-between text-xs font-semibold text-slate-500">
            <span>Thời gian truy vấn OLAP</span>
            <Clock className="h-4 w-4 text-blue-600" />
          </div>
          <div className="mt-2 text-2xl font-bold text-emerald-700">
            {reportsQuery.data?.meta?.executionTimeMs ?? '—'} ms
          </div>
          <div className="mt-1 text-xs text-slate-500">Đọc qua 4 Materialized Views T3</div>
        </div>

        <div className="rounded-xl border border-slate-200 bg-white p-4">
          <div className="flex items-center justify-between text-xs font-semibold text-slate-500">
            <span>Cảnh báo Churn / Hết hạn (KB9)</span>
            <AlertTriangle className="h-4 w-4 text-amber-500" />
          </div>
          <div className="mt-2 text-2xl font-bold text-amber-700">
            {reportsQuery.data?.data.churnAlerts.length ?? 0}
          </div>
          <div className="mt-1 text-xs text-slate-500">Gói ≤ 14 ngày hoặc &gt; 30 ngày chưa tập</div>
        </div>
      </div>

      {/* Charts Row 1 */}
      <div className="grid gap-5 lg:grid-cols-2">
        {/* KB6 Branch Revenue */}
        <div className="rounded-xl border border-slate-200 bg-white p-5">
          <h2 className="mb-4 flex items-center gap-2 text-sm font-bold text-slate-900">
            <BarChart3 className="h-4 w-4 text-indigo-600" />
            Doanh thu thực thu theo Chi nhánh (Triệu ₫ — KB6)
          </h2>
          <div className="h-72 w-full">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={branchChartData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" />
                <XAxis dataKey="maCN" tick={{ fontSize: 11 }} />
                <YAxis tick={{ fontSize: 11 }} />
                <Tooltip />
                <Bar dataKey="thucThuTrieu" name="Thực thu (tr ₫)" fill="#4f46e5" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>

        {/* KB5 Hourly Check-in Traffic */}
        <div className="rounded-xl border border-slate-200 bg-white p-5">
          <h2 className="mb-4 flex items-center gap-2 text-sm font-bold text-slate-900">
            <Clock className="h-4 w-4 text-emerald-600" />
            Lưu lượng Check-in theo Khung giờ (Giờ cao điểm 17h–20h — KB5)
          </h2>
          <div className="h-72 w-full">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart data={hourlyChartData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" />
                <XAxis dataKey="gio" tick={{ fontSize: 11 }} />
                <YAxis tick={{ fontSize: 11 }} />
                <Tooltip />
                <Area
                  type="monotone"
                  dataKey="soLuot"
                  name="Lượt check-in"
                  stroke="#059669"
                  fill="#d1fae5"
                  strokeWidth={2}
                />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </div>
      </div>

      {/* Monthly Revenue Chart */}
      <div className="rounded-xl border border-slate-200 bg-white p-5">
        <h2 className="mb-4 text-sm font-bold text-slate-900">Xu hướng Doanh thu theo Tháng (Triệu ₫)</h2>
        <div className="h-64 w-full">
          <ResponsiveContainer width="100%" height="100%">
            <BarChart data={monthlyChartData}>
              <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" />
              <XAxis dataKey="thang" tick={{ fontSize: 11 }} />
              <YAxis tick={{ fontSize: 11 }} />
              <Tooltip />
              <Bar dataKey="thucThuTrieu" name="Thực thu (tr ₫)" fill="#0ea5e9" radius={[4, 4, 0, 0]} />
            </BarChart>
          </ResponsiveContainer>
        </div>
      </div>

      {/* Tables Row: KB7 Top Products & KB8 PT Commission */}
      <div className="grid gap-5 lg:grid-cols-2">
        <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
          <div className="border-b border-slate-200 px-4 py-3 text-sm font-bold text-slate-900">
            Top Sản phẩm &amp; Dịch vụ bán chạy (KB7)
          </div>
          <div className="max-h-80 overflow-y-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-slate-50 font-semibold uppercase text-slate-600">
                <tr>
                  <th className="px-4 py-2.5">SP / Dịch vụ</th>
                  <th className="px-4 py-2.5">Số lượng</th>
                  <th className="px-4 py-2.5">Doanh thu gốc</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {(reportsQuery.data?.data.topProducts || []).map((p) => (
                  <tr key={p.maSPDV}>
                    <td className="px-4 py-2.5">
                      <div className="font-semibold text-slate-900">{p.tenSPDV}</div>
                      <div className="font-mono text-slate-400">
                        {p.maSPDV} · {p.loai}
                      </div>
                    </td>
                    <td className="px-4 py-2.5 font-mono font-semibold">
                      {Number(p.tongSoLuong).toLocaleString('vi-VN')}
                    </td>
                    <td className="px-4 py-2.5 font-mono font-semibold text-indigo-700">
                      {formatVndShort(p.tongDoanhThuGoc)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>

        <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
          <div className="border-b border-slate-200 px-4 py-3 text-sm font-bold text-slate-900">
            Hiệu suất &amp; Đánh giá PT theo Tháng/CN (KB8)
          </div>
          <div className="max-h-80 overflow-y-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-slate-50 font-semibold uppercase text-slate-600">
                <tr>
                  <th className="px-4 py-2.5">Tháng / CN</th>
                  <th className="px-4 py-2.5">PT</th>
                  <th className="px-4 py-2.5">Buổi HT</th>
                  <th className="px-4 py-2.5">Điểm TB</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {(reportsQuery.data?.data.ptCommissions || []).map((r, i) => (
                  <tr key={`${r.thang}-${r.maCN}-${r.maPT}-${i}`}>
                    <td className="px-4 py-2.5 font-mono">
                      {r.thang} · {r.maCN}
                    </td>
                    <td className="px-4 py-2.5 font-mono font-semibold">{r.maPT}</td>
                    <td className="px-4 py-2.5 font-mono">{r.soBuoiHoanThanh}</td>
                    <td className="px-4 py-2.5 font-mono font-semibold text-amber-600">
                      {r.diemTrungBinh ? `${r.diemTrungBinh} ★ (${r.soLuotDanhGia})` : '—'}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      </div>

      {/* Churn Alerts (KB9) & Class Capacity (KB10) */}
      <div className="grid gap-5 lg:grid-cols-2">
        <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
          <div className="flex items-center gap-2 border-b border-slate-200 px-4 py-3 text-sm font-bold text-slate-900">
            <AlertTriangle className="h-4 w-4 text-amber-500" />
            Danh sách Chăm sóc / Churn (KB9)
          </div>
          <div className="max-h-72 overflow-y-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-slate-50 font-semibold uppercase text-slate-600">
                <tr>
                  <th className="px-4 py-2.5">Hội viên</th>
                  <th className="px-4 py-2.5">Gói đang dùng</th>
                  <th className="px-4 py-2.5">Hạn / Chưa tập</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {(reportsQuery.data?.data.churnAlerts || []).map((c) => (
                  <tr key={c.maGoiDaMua}>
                    <td className="px-4 py-2.5">
                      <div className="font-semibold text-slate-900">{c.tenHV}</div>
                      <div className="font-mono text-slate-400">
                        {c.maHV} · {c.soDienThoai}
                      </div>
                    </td>
                    <td className="px-4 py-2.5">
                      <div className="font-medium">{c.tenSPDV}</div>
                      <div className="font-mono text-slate-400">{c.maGoiDaMua}</div>
                    </td>
                    <td className="px-4 py-2.5 text-amber-700">
                      {c.soNgayConLai !== null && <div>Còn {c.soNgayConLai} ngày</div>}
                      {c.soNgayChuaTap !== null && <div>Nghỉ {c.soNgayChuaTap} ngày</div>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>

        <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
          <div className="flex items-center gap-2 border-b border-slate-200 px-4 py-3 text-sm font-bold text-slate-900">
            <Dumbbell className="h-4 w-4 text-indigo-600" />
            Công suất Lấp đầy Lớp học (KB10)
          </div>
          <div className="max-h-72 overflow-y-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-slate-50 font-semibold uppercase text-slate-600">
                <tr>
                  <th className="px-4 py-2.5">Lớp học / CN</th>
                  <th className="px-4 py-2.5">Đăng ký</th>
                  <th className="px-4 py-2.5">Tỷ lệ lấp đầy</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {(reportsQuery.data?.data.classCapacity || []).map((lop) => (
                  <tr key={lop.maLopHoc}>
                    <td className="px-4 py-2.5">
                      <div className="font-semibold text-slate-900">{lop.tenLop}</div>
                      <div className="font-mono text-slate-400">
                        {lop.maLopHoc} · {lop.maCN}
                      </div>
                    </td>
                    <td className="px-4 py-2.5 font-mono">
                      {lop.soLuongDaDangKy} / {lop.soLuongToiDa}
                    </td>
                    <td className="px-4 py-2.5 font-mono font-bold text-indigo-700">
                      {lop.tyLeLapDay ?? 0}%
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </div>
  );
}
