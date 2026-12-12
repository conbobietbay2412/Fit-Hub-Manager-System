import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  CheckCircle2,
  CreditCard,
  Minus,
  Package,
  Plus,
  Receipt,
  Search,
  ShoppingCart,
  Tag,
  Trash2,
} from 'lucide-react';
import React, { useMemo, useState } from 'react';
import { fetchMembers, MemberItem } from '../api/members';
import {
  CatalogItem,
  createPosInvoice,
  fetchPosCatalog,
  fetchPosInvoices,
  payPosInvoice,
} from '../api/pos';
import { useAuth } from '../stores/auth-context';

interface CartLine {
  item: CatalogItem;
  soLuong: number;
}

function formatVnd(val: string | number | null | undefined) {
  const num = Number(val || 0);
  return `${num.toLocaleString('vi-VN')} ₫`;
}

export function POSPage() {
  const { user } = useAuth();
  const queryClient = useQueryClient();

  const [selectedBranch, setSelectedBranch] = useState(user?.maCN || 'CN01');
  const [catalogFilter, setCatalogFilter] = useState<'ALL' | 'DichVu' | 'SanPham'>('ALL');
  const [searchItem, setSearchItem] = useState('');

  // Member picker
  const [memberKeyword, setMemberKeyword] = useState('');
  const [selectedMember, setSelectedMember] = useState<MemberItem | null>(null);

  // Cart & Promotion
  const [cart, setCart] = useState<CartLine[]>([]);
  const [selectedMaKM, setSelectedMaKM] = useState('');

  // Payment
  const [pendingInvoice, setPendingInvoice] = useState<{
    maHD: string;
    tongHoaDonGoc: number;
    tongHoaDonKhuyenMai: number;
  } | null>(null);
  const [phuongThuc, setPhuongThuc] = useState<'Tiền mặt' | 'VNPAY' | 'Thẻ' | 'Chuyển khoản'>('Tiền mặt');
  const [maGiaoDich, setMaGiaoDich] = useState('');

  const [feedback, setFeedback] = useState<{ type: 'success' | 'error'; text: string } | null>(null);
  const [tab, setTab] = useState<'pos' | 'invoices'>('pos');

  const catalogQuery = useQuery({
    queryKey: ['pos-catalog', selectedBranch],
    queryFn: () => fetchPosCatalog(user?.maCN || selectedBranch),
  });

  const membersQuery = useQuery({
    queryKey: ['pos-members', memberKeyword],
    queryFn: () => fetchMembers({ q: memberKeyword.trim() || undefined, page: 1, limit: 6 }),
    enabled: memberKeyword.trim().length > 0,
  });

  const invoicesQuery = useQuery({
    queryKey: ['pos-invoices', selectedBranch],
    queryFn: () => fetchPosInvoices({ maCN: user?.maCN || selectedBranch }),
  });

  // Map MaSP -> FEFO active lot
  const fefoByProduct = useMemo(() => {
    const map = new Map<string, { maLo: string; soLuongTon: number; hanSuDung: string | null }>();
    for (const lot of catalogQuery.data?.data.stock || []) {
      if (lot.laLoDangBan) {
        map.set(lot.maSP, {
          maLo: lot.maLo,
          soLuongTon: lot.soLuongTon,
          hanSuDung: lot.hanSuDung,
        });
      }
    }
    return map;
  }, [catalogQuery.data]);

  const filteredCatalog = useMemo(() => {
    const items = catalogQuery.data?.data.items || [];
    return items.filter((it) => {
      if (catalogFilter !== 'ALL' && it.loai !== catalogFilter) return false;
      if (searchItem.trim().length > 0) {
        const q = searchItem.trim().toLowerCase();
        return (
          it.maSPDV.toLowerCase().includes(q) ||
          it.tenSPDV.toLowerCase().includes(q) ||
          it.tenDanhMuc.toLowerCase().includes(q)
        );
      }
      return true;
    });
  }, [catalogQuery.data, catalogFilter, searchItem]);

  const rawTotal = useMemo(
    () => cart.reduce((sum, line) => sum + Number(line.item.giaNiemYet) * line.soLuong, 0),
    [cart]
  );

  const selectedPromo = useMemo(
    () => (catalogQuery.data?.data.promotions || []).find((p) => p.maKM === selectedMaKM) || null,
    [catalogQuery.data, selectedMaKM]
  );

  const estimatedFinalTotal = useMemo(() => {
    if (!selectedPromo) return rawTotal;
    const discount = Math.min(
      Math.round(rawTotal * Number(selectedPromo.phanTramGiam)),
      selectedPromo.giamToiDa !== null ? Number(selectedPromo.giamToiDa) : rawTotal
    );
    return Math.max(0, rawTotal - discount);
  }, [rawTotal, selectedPromo]);

  const createInvoiceMutation = useMutation({
    mutationFn: createPosInvoice,
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Đã tạo hóa đơn nháp ${res.data.maHD} (tự động gắn lô FEFO). Tiến hành thanh toán bên dưới.`,
      });
      setPendingInvoice({
        maHD: res.data.maHD,
        tongHoaDonGoc: Number(res.data.tongHoaDonGoc),
        tongHoaDonKhuyenMai: Number(res.data.tongHoaDonKhuyenMai),
      });
      setCart([]);
      void queryClient.invalidateQueries({ queryKey: ['pos-invoices'] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string; pgCode?: string } } } };
      const pgCode = axiosErr.response?.data?.error?.pgCode;
      setFeedback({
        type: 'error',
        text: `${pgCode ? `[${pgCode}] ` : ''}${axiosErr.response?.data?.error?.message || 'Tạo hóa đơn thất bại.'}`,
      });
    },
  });

  const payMutation = useMutation({
    mutationFn: ({ maHD, soTien }: { maHD: string; soTien: number }) =>
      payPosInvoice(maHD, {
        soTien,
        phuongThuc,
        maGiaoDich: maGiaoDich.trim() || null,
      }),
    onSuccess: (res) => {
      setFeedback({
        type: 'success',
        text: `Thanh toán thành công (${res.data.maThanhToan})! Cộng +${res.data.diemCong} điểm (Tổng: ${res.data.tongDiem} đ · Hạng: ${res.data.maHang}). Gói dịch vụ đã được sinh ở trạng thái "Chưa kích hoạt".`,
      });
      setPendingInvoice(null);
      setMaGiaoDich('');
      void queryClient.invalidateQueries({ queryKey: ['pos-catalog'] });
      void queryClient.invalidateQueries({ queryKey: ['pos-invoices'] });
    },
    onError: (err: unknown) => {
      const axiosErr = err as { response?: { data?: { error?: { message?: string; pgCode?: string } } } };
      const pgCode = axiosErr.response?.data?.error?.pgCode;
      setFeedback({
        type: 'error',
        text: `${pgCode ? `[${pgCode}] ` : ''}${axiosErr.response?.data?.error?.message || 'Thanh toán thất bại.'}`,
      });
    },
  });

  const addToCart = (item: CatalogItem) => {
    setCart((prev) => {
      const idx = prev.findIndex((l) => l.item.maSPDV === item.maSPDV);
      if (idx >= 0) {
        const copy = [...prev];
        copy[idx] = { ...copy[idx], soLuong: copy[idx].soLuong + 1 };
        return copy;
      }
      return [...prev, { item, soLuong: 1 }];
    });
  };

  const updateQty = (maSPDV: string, delta: number) => {
    setCart((prev) =>
      prev
        .map((l) => (l.item.maSPDV === maSPDV ? { ...l, soLuong: l.soLuong + delta } : l))
        .filter((l) => l.soLuong > 0)
    );
  };

  const handleCreateInvoice = () => {
    if (!selectedMember || cart.length === 0) return;
    setFeedback(null);
    createInvoiceMutation.mutate({
      maCN: user?.maCN || selectedBranch,
      maHV: selectedMember.maHV,
      maKM: selectedMaKM || null,
      items: cart.map((l) => ({ MaSPDV: l.item.maSPDV, SoLuong: l.soLuong })),
    });
  };

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Quầy Bán hàng &amp; Thu ngân POS (QT03, QT04)</h1>
          <p className="mt-1 text-xs text-slate-500">
            Xuất kho tự động theo <code className="font-mono">LoDangBan</code> (FEFO) · Thanh toán idempotent qua{' '}
            <code className="font-mono">fn_thanh_toan</code> (tích điểm &amp; nâng hạng nguyên tử)
          </p>
        </div>

        <div className="flex items-center gap-2">
          <div className="flex rounded-lg border border-slate-200 bg-white p-0.5 text-xs font-semibold">
            <button
              type="button"
              onClick={() => setTab('pos')}
              className={`rounded-md px-3 py-1.5 ${tab === 'pos' ? 'bg-indigo-600 text-white' : 'text-slate-600'}`}
            >
              Lập hóa đơn
            </button>
            <button
              type="button"
              onClick={() => setTab('invoices')}
              className={`rounded-md px-3 py-1.5 ${tab === 'invoices' ? 'bg-indigo-600 text-white' : 'text-slate-600'}`}
            >
              Hóa đơn chi nhánh ({invoicesQuery.data?.data.length ?? 0})
            </button>
          </div>

          {user?.maCN ? (
            <span className="rounded-lg border border-indigo-200 bg-indigo-50 px-3 py-1.5 text-xs font-semibold text-indigo-700">
              {user.maCN}
            </span>
          ) : (
            <select
              value={selectedBranch}
              onChange={(e) => setSelectedBranch(e.target.value)}
              className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold text-slate-700"
            >
              {(catalogQuery.data?.data.branches || [{ maCN: 'CN01', tenCN: 'CN01' }]).map((b) => (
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

      {tab === 'pos' ? (
        <div className="grid gap-5 lg:grid-cols-12">
          {/* Left: Catalog */}
          <div className="space-y-4 lg:col-span-7">
            <div className="flex flex-wrap items-center gap-2 rounded-xl border border-slate-200 bg-white p-3">
              <div className="relative min-w-[200px] flex-1">
                <Search className="pointer-events-none absolute left-3 top-2.5 h-4 w-4 text-slate-400" />
                <input
                  type="text"
                  value={searchItem}
                  onChange={(e) => setSearchItem(e.target.value)}
                  placeholder="Tìm gói tập hoặc sản phẩm..."
                  className="w-full rounded-lg border border-slate-300 py-1.5 pl-9 pr-3 text-sm focus:border-indigo-500 focus:outline-none"
                />
              </div>
              {(['ALL', 'DichVu', 'SanPham'] as const).map((t) => (
                <button
                  key={t}
                  type="button"
                  onClick={() => setCatalogFilter(t)}
                  className={`rounded-lg px-3 py-1.5 text-xs font-semibold ${
                    catalogFilter === t ? 'bg-slate-900 text-white' : 'bg-slate-100 text-slate-600'
                  }`}
                >
                  {t === 'ALL' ? 'Tất cả' : t === 'DichVu' ? 'Gói dịch vụ' : 'Sản phẩm (FEFO)'}
                </button>
              ))}
            </div>

            <div className="grid gap-3 sm:grid-cols-2">
              {filteredCatalog.map((item) => {
                const fefo = item.loai === 'SanPham' ? fefoByProduct.get(item.maSPDV) : undefined;
                return (
                  <div
                    key={item.maSPDV}
                    className="flex flex-col justify-between rounded-xl border border-slate-200 bg-white p-4 transition-shadow hover:shadow-sm"
                  >
                    <div>
                      <div className="flex items-start justify-between gap-2">
                        <span className="font-mono text-[11px] font-semibold text-indigo-600">{item.maSPDV}</span>
                        <span
                          className={`rounded px-2 py-0.5 text-[11px] font-semibold ${
                            item.loai === 'DichVu'
                              ? 'bg-purple-50 text-purple-700'
                              : 'bg-amber-50 text-amber-800'
                          }`}
                        >
                          {item.loai === 'DichVu' ? item.hinhThucSuDung || 'Dịch vụ' : 'Sản phẩm'}
                        </span>
                      </div>
                      <h3 className="mt-1 text-sm font-bold text-slate-900">{item.tenSPDV}</h3>
                      <p className="mt-0.5 text-xs text-slate-500">
                        {item.tenDanhMuc}
                        {item.thoiHan ? ` · ${item.thoiHan}` : ''}
                        {item.soBuoi ? ` · ${item.soBuoi} buổi` : ''}
                      </p>

                      {item.loai === 'SanPham' && (
                        <div className="mt-2 flex items-center gap-1.5 text-[11px]">
                          <Package className="h-3.5 w-3.5 text-slate-400" />
                          {fefo ? (
                            <span className="font-mono text-emerald-700">
                              Lô FEFO: {fefo.maLo} (Còn {fefo.soLuongTon})
                            </span>
                          ) : (
                            <span className="text-red-600">Hết hàng tại {user?.maCN || selectedBranch}</span>
                          )}
                        </div>
                      )}
                    </div>

                    <div className="mt-3 flex items-center justify-between border-t border-slate-100 pt-3">
                      <span className="text-sm font-bold text-slate-900">{formatVnd(item.giaNiemYet)}</span>
                      <button
                        type="button"
                        disabled={item.loai === 'SanPham' && !fefo}
                        onClick={() => addToCart(item)}
                        className="inline-flex items-center gap-1 rounded-lg bg-indigo-600 px-3 py-1.5 text-xs font-semibold text-white hover:bg-indigo-700 disabled:opacity-40"
                      >
                        <Plus className="h-3.5 w-3.5" />
                        Thêm
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          </div>

          {/* Right: Cart + Checkout */}
          <div className="space-y-4 lg:col-span-5">
            {/* Select Member */}
            <div className="rounded-xl border border-slate-200 bg-white p-4">
              <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-slate-600">
                1. Chọn Hội viên mua hàng
              </label>
              <input
                type="text"
                value={memberKeyword}
                onChange={(e) => setMemberKeyword(e.target.value)}
                placeholder="Nhập Mã HV (HV00001), Tên hoặc SĐT..."
                className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm focus:border-indigo-500 focus:outline-none"
              />
              {membersQuery.data?.data.items && membersQuery.data.data.items.length > 0 && !selectedMember && (
                <div className="mt-2 max-h-40 divide-y divide-slate-100 overflow-y-auto rounded-lg border border-slate-200">
                  {membersQuery.data.data.items.map((hv) => (
                    <button
                      key={hv.maHV}
                      type="button"
                      onClick={() => {
                        setSelectedMember(hv);
                        setMemberKeyword('');
                      }}
                      className="flex w-full items-center justify-between px-3 py-2 text-left text-xs hover:bg-indigo-50"
                    >
                      <span>
                        <strong className="text-slate-900">{hv.tenHV}</strong> ({hv.maHV})
                      </span>
                      <span className="text-slate-500">
                        {hv.tenHang} · {hv.tongDiem}đ
                      </span>
                    </button>
                  ))}
                </div>
              )}

              {selectedMember && (
                <div className="mt-2 flex items-center justify-between rounded-lg border border-indigo-200 bg-indigo-50 px-3 py-2 text-xs">
                  <div>
                    <div className="font-bold text-indigo-950">
                      {selectedMember.tenHV} ({selectedMember.maHV})
                    </div>
                    <div className="text-indigo-700">
                      {selectedMember.soDienThoai} · Hạng {selectedMember.tenHang} ({selectedMember.tongDiem} đ)
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={() => setSelectedMember(null)}
                    className="font-semibold text-indigo-700 underline"
                  >
                    Đổi
                  </button>
                </div>
              )}
            </div>

            {/* Cart */}
            <div className="rounded-xl border border-slate-200 bg-white p-4">
              <div className="mb-3 flex items-center justify-between">
                <h2 className="flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide text-slate-600">
                  <ShoppingCart className="h-4 w-4" />
                  2. Giỏ hàng ({cart.length})
                </h2>
                {cart.length > 0 && (
                  <button
                    type="button"
                    onClick={() => setCart([])}
                    className="text-xs text-red-600 hover:underline"
                  >
                    Xóa hết
                  </button>
                )}
              </div>

              {cart.length === 0 ? (
                <p className="py-6 text-center text-xs text-slate-400">Chưa có sản phẩm/dịch vụ nào trong giỏ.</p>
              ) : (
                <div className="space-y-2.5">
                  {cart.map((line) => (
                    <div
                      key={line.item.maSPDV}
                      className="flex items-center justify-between gap-2 rounded-lg border border-slate-100 p-2.5 text-xs"
                    >
                      <div className="min-w-0 flex-1">
                        <div className="truncate font-semibold text-slate-900">{line.item.tenSPDV}</div>
                        <div className="font-mono text-[11px] text-slate-500">
                          {formatVnd(line.item.giaNiemYet)} × {line.soLuong}
                        </div>
                      </div>
                      <div className="flex items-center gap-1.5">
                        <button
                          type="button"
                          onClick={() => updateQty(line.item.maSPDV, -1)}
                          className="rounded border border-slate-200 p-1 hover:bg-slate-100"
                        >
                          <Minus className="h-3 w-3" />
                        </button>
                        <span className="w-6 text-center font-mono font-semibold">{line.soLuong}</span>
                        <button
                          type="button"
                          onClick={() => updateQty(line.item.maSPDV, 1)}
                          className="rounded border border-slate-200 p-1 hover:bg-slate-100"
                        >
                          <Plus className="h-3 w-3" />
                        </button>
                        <button
                          type="button"
                          onClick={() => updateQty(line.item.maSPDV, -line.soLuong)}
                          className="ml-1 rounded p-1 text-red-500 hover:bg-red-50"
                        >
                          <Trash2 className="h-3.5 w-3.5" />
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}

              {/* Promotion */}
              <div className="mt-4 border-t border-slate-100 pt-3">
                <label className="mb-1 flex items-center gap-1 text-xs font-semibold text-slate-600">
                  <Tag className="h-3.5 w-3.5" />
                  Khuyến mãi áp dụng
                </label>
                <select
                  value={selectedMaKM}
                  onChange={(e) => setSelectedMaKM(e.target.value)}
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-xs"
                >
                  <option value="">-- Không áp dụng mã --</option>
                  {(catalogQuery.data?.data.promotions || []).map((km) => (
                    <option key={km.maKM} value={km.maKM}>
                      {km.maKM} — {km.tenKM} (-{(Number(km.phanTramGiam) * 100).toFixed(0)}%)
                    </option>
                  ))}
                </select>
              </div>

              {/* Totals */}
              <div className="mt-4 space-y-1 border-t border-slate-100 pt-3 text-xs">
                <div className="flex justify-between text-slate-500">
                  <span>Tổng tiền gốc:</span>
                  <span className="font-mono">{formatVnd(rawTotal)}</span>
                </div>
                <div className="flex justify-between text-sm font-bold text-slate-900">
                  <span>Thành tiền dự kiến:</span>
                  <span className="font-mono text-indigo-700">{formatVnd(estimatedFinalTotal)}</span>
                </div>
              </div>

              <button
                type="button"
                disabled={!selectedMember || cart.length === 0 || createInvoiceMutation.isPending}
                onClick={handleCreateInvoice}
                className="mt-4 flex w-full items-center justify-center gap-2 rounded-xl bg-indigo-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-indigo-700 disabled:opacity-40"
              >
                <Receipt className="h-4 w-4" />
                {createInvoiceMutation.isPending ? 'Đang lập hóa đơn...' : 'Lập Hóa đơn (Gắn lô FEFO)'}
              </button>
            </div>

            {/* Payment Box for pending invoice */}
            {pendingInvoice && (
              <div className="rounded-xl border-2 border-emerald-500 bg-emerald-50/40 p-4">
                <h2 className="flex items-center gap-1.5 text-sm font-bold text-emerald-900">
                  <CreditCard className="h-4 w-4" />
                  3. Thanh toán Hóa đơn {pendingInvoice.maHD}
                </h2>
                <div className="mt-2 space-y-1 text-xs text-slate-700">
                  <div className="flex justify-between">
                    <span>Tổng gốc:</span>
                    <span className="font-mono">{formatVnd(pendingInvoice.tongHoaDonGoc)}</span>
                  </div>
                  <div className="flex justify-between font-bold text-emerald-800">
                    <span>Số tiền phải thu:</span>
                    <span className="font-mono text-base">{formatVnd(pendingInvoice.tongHoaDonKhuyenMai)}</span>
                  </div>
                </div>

                <div className="mt-3 grid grid-cols-2 gap-2">
                  <select
                    value={phuongThuc}
                    onChange={(e) =>
                      setPhuongThuc(e.target.value as 'Tiền mặt' | 'VNPAY' | 'Thẻ' | 'Chuyển khoản')
                    }
                    className="rounded-lg border border-slate-300 bg-white px-2.5 py-2 text-xs"
                  >
                    <option value="Tiền mặt">Tiền mặt</option>
                    <option value="VNPAY">VNPAY</option>
                    <option value="Thẻ">Thẻ</option>
                    <option value="Chuyển khoản">Chuyển khoản</option>
                  </select>
                  <input
                    type="text"
                    value={maGiaoDich}
                    onChange={(e) => setMaGiaoDich(e.target.value)}
                    placeholder="Mã GD (tùy chọn)"
                    className="rounded-lg border border-slate-300 bg-white px-2.5 py-2 text-xs"
                  />
                </div>

                <button
                  type="button"
                  disabled={payMutation.isPending}
                  onClick={() =>
                    payMutation.mutate({
                      maHD: pendingInvoice.maHD,
                      soTien: pendingInvoice.tongHoaDonKhuyenMai,
                    })
                  }
                  className="mt-3 flex w-full items-center justify-center gap-2 rounded-xl bg-emerald-600 px-4 py-2.5 text-sm font-bold text-white hover:bg-emerald-700 disabled:opacity-50"
                >
                  <CheckCircle2 className="h-4 w-4" />
                  {payMutation.isPending ? 'Đang xử lý fn_thanh_toan...' : 'Xác nhận Thanh toán & Kích hoạt tích điểm'}
                </button>
              </div>
            )}
          </div>
        </div>
      ) : (
        /* Invoices History Table */
        <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-slate-200 bg-slate-50 text-xs font-semibold uppercase text-slate-600">
                <tr>
                  <th className="px-4 py-3">Mã HĐ</th>
                  <th className="px-4 py-3">Hội viên</th>
                  <th className="px-4 py-3">Ngày lập</th>
                  <th className="px-4 py-3">Tổng thực thu</th>
                  <th className="px-4 py-3">Trạng thái</th>
                  <th className="px-4 py-3">Thao tác</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {(invoicesQuery.data?.data || []).map((hd) => (
                  <tr key={hd.maHD} className="hover:bg-slate-50">
                    <td className="px-4 py-3 font-mono text-xs font-bold text-slate-900">
                      {hd.maHD}
                      <div className="font-normal text-slate-400">{hd.maCN}</div>
                    </td>
                    <td className="px-4 py-3">
                      <div className="font-medium text-slate-900">{hd.tenHV}</div>
                      <div className="font-mono text-xs text-slate-500">
                        {hd.maHV} · {hd.tenHang}
                      </div>
                    </td>
                    <td className="px-4 py-3 text-xs text-slate-600">
                      {new Date(hd.ngayLap).toLocaleString('vi-VN')}
                    </td>
                    <td className="px-4 py-3 font-mono text-xs font-semibold text-slate-900">
                      {formatVnd(hd.tongHoaDonKhuyenMai)}
                      {hd.phuongThuc && <div className="font-sans font-normal text-slate-500">{hd.phuongThuc}</div>}
                    </td>
                    <td className="px-4 py-3">
                      <span
                        className={`inline-block rounded px-2 py-0.5 text-xs font-semibold ${
                          hd.trangThai === 'Đã thanh toán'
                            ? 'bg-emerald-50 text-emerald-700'
                            : hd.trangThai === 'Chờ thanh toán'
                              ? 'bg-amber-50 text-amber-700'
                              : 'bg-slate-100 text-slate-600'
                        }`}
                      >
                        {hd.trangThai}
                      </span>
                    </td>
                    <td className="px-4 py-3">
                      {hd.trangThai === 'Chờ thanh toán' && (
                        <button
                          type="button"
                          onClick={() => {
                            setPendingInvoice({
                              maHD: hd.maHD,
                              tongHoaDonGoc: Number(hd.tongHoaDonGoc),
                              tongHoaDonKhuyenMai: Number(hd.tongHoaDonKhuyenMai),
                            });
                            setTab('pos');
                          }}
                          className="rounded bg-emerald-600 px-2.5 py-1 text-xs font-semibold text-white hover:bg-emerald-700"
                        >
                          Thu tiền
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </div>
  );
}
