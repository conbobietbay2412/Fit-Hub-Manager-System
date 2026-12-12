import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  AlertTriangle,
  ArrowRightLeft,
  CheckCircle2,
  PackagePlus,
  Search,
} from 'lucide-react';
import React, { useState } from 'react';
import { fetchInventoryData, importStockBatch, transferStockBatch } from '../api/inventory';
import { useAuth } from '../stores/auth-context';

const ALL_BRANCHES = Array.from({ length: 12 }, (_, i) => `CN${String(i + 1).padStart(2, '0')}`);

const HSD_BADGE: Record<string, string> = {
  'Đã hết hạn': 'bg-red-100 text-red-800 border-red-200',
  'Sắp hết hạn': 'bg-amber-100 text-amber-800 border-amber-200',
  'Còn hạn': 'bg-emerald-50 text-emerald-700 border-emerald-200',
  'Không HSD': 'bg-slate-100 text-slate-600 border-slate-200',
};

export function InventoryPage() {
  const { user } = useAuth();
  const queryClient = useQueryClient();

  const [selectedBranch, setSelectedBranch] = useState(user?.maCN || 'CN01');
  const [searchQ, setSearchQ] = useState('');
  const [onlyActive, setOnlyActive] = useState(false);
  const [feedback, setFeedback] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  // Import form
  const [importMaSP, setImportMaSP] = useState('');
  const [importQty, setImportQty] = useState(20);
  const [importNsx, setImportNsx] = useState(() => new Date().toISOString().slice(0, 10));
  const [importHsd, setImportHsd] = useState('');

  // Transfer form
  const [transferMaLo, setTransferMaLo] = useState('');
  const [transferToCN, setTransferToCN] = useState(user?.maCN === 'CN02' ? 'CN01' : 'CN02');
  const [transferQty, setTransferQty] = useState(5);

  const inventoryQuery = useQuery({
    queryKey: ['inventory', selectedBranch, searchQ, onlyActive],
    queryFn: () =>
      fetchInventoryData({
        maCN: user?.maCN || selectedBranch,
        q: searchQ.trim(),
        onlyActive,
      }),
  });

  const onError = (err: unknown, fallback: string) => {
    const axiosErr = err as { response?: { data?: { error?: { message?: string; pgCode?: string } } } };
    const pgCode = axiosErr.response?.data?.error?.pgCode;
    setFeedback({
      type: 'error',
      text: `${pgCode ? `[${pgCode}] ` : ''}${axiosErr.response?.data?.error?.message || fallback}`,
    });
  };

  const importMut = useMutation({
    mutationFn: importStockBatch,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã nhập kho phiếu ${res.data.maPhieu} và cập nhật LoDangBan theo nguyên tắc FEFO.`,
      });
      void queryClient.invalidateQueries({ queryKey: ['inventory'] });
    },
    onError: (err) => onError(err, 'Nhập kho thất bại.'),
  });

  const transferMut = useMutation({
    mutationFn: transferStockBatch,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã điều chuyển kho phiếu ${res.data.maPhieuDieuChuyen} (đồng bộ tồn kho & LoDangBan 2 chi nhánh).`,
      });
      void queryClient.invalidateQueries({ queryKey: ['inventory'] });
    },
    onError: (err) => onError(err, 'Điều chuyển kho thất bại.'),
  });

  const currentCN = user?.maCN || selectedBranch;
  const expiringCount = (inventoryQuery.data?.data.stock || []).filter(
    (s) => s.soLuongTon > 0 && (s.tinhTrangHsd === 'Sắp hết hạn' || s.tinhTrangHsd === 'Đã hết hạn')
  ).length;

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Quản lý Kho theo Lô &amp; FEFO (QT07, QT08)</h1>
          <p className="mt-1 text-xs text-slate-500">
            Theo dõi <code className="font-mono">v_tonkho_chi_nhanh</code>, nhập lô (<code className="font-mono">fn_nhap_kho</code>) và điều chuyển nguyên tử (<code className="font-mono">fn_dieu_chuyen_kho</code>)
          </p>
        </div>

        <div className="flex items-center gap-2">
          {expiringCount > 0 && (
            <span className="inline-flex items-center gap-1 rounded-lg border border-amber-200 bg-amber-50 px-3 py-1.5 text-xs font-semibold text-amber-800">
              <AlertTriangle className="h-3.5 w-3.5" />
              {expiringCount} lô sắp/đã hết hạn
            </span>
          )}

          {user?.maCN ? (
            <span className="rounded-lg border border-indigo-200 bg-indigo-50 px-3 py-1.5 text-xs font-semibold text-indigo-700">
              Chi nhánh: {user.maCN}
            </span>
          ) : (
            <select
              value={selectedBranch}
              onChange={(e) => setSelectedBranch(e.target.value)}
              className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold"
            >
              {(inventoryQuery.data?.data.branches || [{ maCN: 'CN01', tenCN: 'CN01' }]).map((b) => (
                <option key={b.maCN} value={b.maCN}>
                  {b.maCN} — {b.tenCN}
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
        {/* Left: Stock Table */}
        <div className="space-y-4 lg:col-span-8">
          <div className="flex flex-wrap items-center gap-3 rounded-xl border border-slate-200 bg-white p-3">
            <div className="relative min-w-[220px] flex-1">
              <Search className="pointer-events-none absolute left-3 top-2.5 h-4 w-4 text-slate-400" />
              <input
                type="text"
                value={searchQ}
                onChange={(e) => setSearchQ(e.target.value)}
                placeholder="Tìm mã lô, mã SP hoặc tên sản phẩm..."
                className="w-full rounded-lg border border-slate-300 py-1.5 pl-9 pr-3 text-xs focus:border-indigo-500 focus:outline-none"
              />
            </div>
            <label className="flex cursor-pointer items-center gap-2 text-xs font-medium text-slate-700">
              <input
                type="checkbox"
                checked={onlyActive}
                onChange={(e) => setOnlyActive(e.target.checked)}
              />
              Chỉ hiện lô đang bán (FEFO)
            </label>
          </div>

          <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
            <div className="overflow-x-auto">
              <table className="w-full text-left text-sm">
                <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                  <tr>
                    <th className="px-4 py-3">Mã lô / CN</th>
                    <th className="px-4 py-3">Sản phẩm</th>
                    <th className="px-4 py-3">Tồn kho</th>
                    <th className="px-4 py-3">Hạn sử dụng</th>
                    <th className="px-4 py-3">Trạng thái FEFO</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {(inventoryQuery.data?.data.stock || []).map((lot) => (
                    <tr
                      key={`${lot.maCN}-${lot.maLo}`}
                      onClick={() => setTransferMaLo(lot.maLo)}
                      className="cursor-pointer hover:bg-indigo-50/40"
                    >
                      <td className="px-4 py-3 font-mono text-xs">
                        <div className="font-bold text-slate-900">{lot.maLo}</div>
                        <div className="text-slate-400">{lot.maCN}</div>
                      </td>
                      <td className="px-4 py-3 text-xs">
                        <div className="font-semibold text-slate-900">{lot.tenSPDV}</div>
                        <div className="font-mono text-slate-500">{lot.maSP}</div>
                      </td>
                      <td className="px-4 py-3 font-mono text-xs font-bold text-slate-900">
                        {lot.soLuongTon}
                      </td>
                      <td className="px-4 py-3 text-xs">
                        <div>{lot.hanSuDung ? new Date(lot.hanSuDung).toLocaleDateString('vi-VN') : '—'}</div>
                        <span
                          className={`mt-0.5 inline-block rounded border px-1.5 py-0.5 text-[10px] font-semibold ${
                            HSD_BADGE[lot.tinhTrangHsd] || ''
                          }`}
                        >
                          {lot.tinhTrangHsd}
                        </span>
                      </td>
                      <td className="px-4 py-3">
                        {lot.laLoDangBan ? (
                          <span className="rounded bg-indigo-100 px-2 py-0.5 text-xs font-semibold text-indigo-800">
                            Đang bán (FEFO)
                          </span>
                        ) : (
                          <span className="text-xs text-slate-400">Dự trữ</span>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        </div>

        {/* Right: Import & Transfer */}
        <div className="space-y-4 lg:col-span-4">
          {/* Import Stock */}
          <form
            onSubmit={(e) => {
              e.preventDefault();
              if (!importMaSP) return;
              importMut.mutate({
                maCNNhap: currentCN,
                ngayNhap: new Date().toISOString().slice(0, 10),
                items: [
                  {
                    MaSP: importMaSP,
                    SoLuongNhap: importQty,
                    NgaySanXuat: importNsx,
                    HanSuDung: importHsd || null,
                  },
                ],
              });
            }}
            className="space-y-3 rounded-xl border border-slate-200 bg-white p-4"
          >
            <div className="flex items-center gap-2 border-b border-slate-100 pb-2 text-sm font-bold text-slate-900">
              <PackagePlus className="h-4 w-4 text-emerald-600" />
              Nhập kho theo Lô (fn_nhap_kho)
            </div>
            <select
              value={importMaSP}
              onChange={(e) => setImportMaSP(e.target.value)}
              required
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
            >
              <option value="">-- Chọn sản phẩm --</option>
              {(inventoryQuery.data?.data.products || []).map((p) => (
                <option key={p.maSPDV} value={p.maSPDV}>
                  {p.maSPDV} · {p.tenSPDV}
                </option>
              ))}
            </select>

            <div className="grid grid-cols-2 gap-2">
              <div>
                <label className="mb-1 block text-[11px] text-slate-500">Số lượng nhập</label>
                <input
                  type="number"
                  min={1}
                  value={importQty}
                  onChange={(e) => setImportQty(Number(e.target.value))}
                  required
                  className="w-full rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
                />
              </div>
              <div>
                <label className="mb-1 block text-[11px] text-slate-500">Ngày sản xuất</label>
                <input
                  type="date"
                  value={importNsx}
                  onChange={(e) => setImportNsx(e.target.value)}
                  required
                  className="w-full rounded-lg border border-slate-300 px-2 py-1.5 text-xs"
                />
              </div>
            </div>

            <div>
              <label className="mb-1 block text-[11px] text-slate-500">Hạn sử dụng (để trống nếu không có)</label>
              <input
                type="date"
                value={importHsd}
                onChange={(e) => setImportHsd(e.target.value)}
                className="w-full rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
              />
            </div>

            <button
              type="submit"
              disabled={!importMaSP || importMut.isPending}
              className="flex w-full items-center justify-center gap-1.5 rounded-lg bg-emerald-600 px-3 py-2 text-xs font-bold text-white hover:bg-emerald-700 disabled:opacity-40"
            >
              <PackagePlus className="h-3.5 w-3.5" />
              Nhập lô vào {currentCN}
            </button>
          </form>

          {/* Transfer Stock */}
          <form
            onSubmit={(e) => {
              e.preventDefault();
              if (!transferMaLo) return;
              transferMut.mutate({
                maCNXuat: currentCN,
                maCNNhan: transferToCN,
                ngayDieuChuyen: new Date().toISOString().slice(0, 10),
                items: [{ MaLo: transferMaLo.trim(), SoLuong: transferQty }],
              });
            }}
            className="space-y-3 rounded-xl border border-slate-200 bg-white p-4"
          >
            <div className="flex items-center gap-2 border-b border-slate-100 pb-2 text-sm font-bold text-slate-900">
              <ArrowRightLeft className="h-4 w-4 text-indigo-600" />
              Điều chuyển Chi nhánh (fn_dieu_chuyen_kho)
            </div>
            <input
              type="text"
              value={transferMaLo}
              onChange={(e) => setTransferMaLo(e.target.value)}
              placeholder="Chọn hoặc nhập Mã lô (VD: LO_01_...)"
              required
              className="w-full rounded-lg border border-slate-300 px-3 py-2 font-mono text-xs"
            />
            <div className="grid grid-cols-2 gap-2">
              <div>
                <label className="mb-1 block text-[11px] text-slate-500">Chi nhánh nhận</label>
                <select
                  value={transferToCN}
                  onChange={(e) => setTransferToCN(e.target.value)}
                  className="w-full rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
                >
                  {ALL_BRANCHES.filter((cn) => cn !== currentCN).map((cn) => (
                    <option key={cn} value={cn}>
                      {cn}
                    </option>
                  ))}
                </select>
              </div>
              <div>
                <label className="mb-1 block text-[11px] text-slate-500">Số lượng</label>
                <input
                  type="number"
                  min={1}
                  value={transferQty}
                  onChange={(e) => setTransferQty(Number(e.target.value))}
                  required
                  className="w-full rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs"
                />
              </div>
            </div>
            <button
              type="submit"
              disabled={!transferMaLo.trim() || transferMut.isPending}
              className="flex w-full items-center justify-center gap-1.5 rounded-lg bg-indigo-600 px-3 py-2 text-xs font-bold text-white hover:bg-indigo-700 disabled:opacity-40"
            >
              <ArrowRightLeft className="h-3.5 w-3.5" />
              Điều chuyển từ {currentCN} → {transferToCN}
            </button>
          </form>
        </div>
      </div>
    </div>
  );
}
