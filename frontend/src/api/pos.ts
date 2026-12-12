import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';

export interface CatalogItem {
  maSPDV: string;
  tenSPDV: string;
  tenDanhMuc: string;
  loai: 'SanPham' | 'DichVu';
  giaNiemYet: string | number;
  thoiHan: string | null;
  soBuoi: number | null;
  hinhThucSuDung: string | null;
}

export interface StockLotItem {
  maCN: string;
  maLo: string;
  maSP: string;
  tenSPDV: string;
  hanSuDung: string | null;
  soLuongTon: number;
  laLoDangBan: boolean;
}

export interface PromotionItem {
  maKM: string;
  tenKM: string;
  maCode: string | null;
  phanTramGiam: string | number;
  giamToiDa: string | number | null;
  giaToiThieuApDung: string | number | null;
  maHangToiThieu: string | null;
  ngayBatDau: string;
  ngayKetThuc: string;
  soLuong: number | null;
  soLuongDaDung: number;
  danhSachChiNhanh: string[];
}

export interface InvoiceItem {
  maHD: string;
  maHV: string;
  tenHV: string;
  soDienThoai: string;
  tenHang: string;
  maCN: string;
  maNV: string | null;
  ngayLap: string;
  maKM: string | null;
  tongHoaDonGoc: string | number;
  tongHoaDonKhuyenMai: string | number;
  trangThai: 'Chờ thanh toán' | 'Đã thanh toán' | 'Đã hủy';
  maThanhToan: string | null;
  soTien: string | number | null;
  phuongThuc: string | null;
  thoiGianThanhToan: string | null;
  trangThaiThanhToan: string | null;
}

export async function fetchPosCatalog(maCN?: string) {
  const res = await apiClient.get<
    ApiSuccess<{
      maCN: string;
      items: CatalogItem[];
      stock: StockLotItem[];
      promotions: PromotionItem[];
      branches: Array<{ maCN: string; tenCN: string }>;
    }>
  >('/pos/catalog', { params: maCN ? { maCN } : undefined });
  return res.data;
}

export async function fetchPosInvoices(params: { maCN?: string; trangThai?: string; q?: string }) {
  const res = await apiClient.get<ApiSuccess<InvoiceItem[]>>('/pos/invoices', { params });
  return res.data;
}

export async function createPosInvoice(payload: {
  maCN?: string;
  maHV: string;
  maKM?: string | null;
  items: Array<{ MaSPDV: string; SoLuong: number }>;
}) {
  const res = await apiClient.post<
    ApiSuccess<{ maHD: string; tongHoaDonGoc: string | number; tongHoaDonKhuyenMai: string | number }>
  >('/pos/invoices', payload);
  return res.data;
}

export async function payPosInvoice(
  maHD: string,
  payload: {
    soTien: number;
    phuongThuc: 'Tiền mặt' | 'VNPAY' | 'Thẻ' | 'Chuyển khoản';
    maGiaoDich?: string | null;
  }
) {
  const res = await apiClient.post<
    ApiSuccess<{
      ketQua: string;
      maThanhToan: string;
      diemCong: number;
      tongDiem: number;
      maHang: string;
    }>
  >(`/pos/invoices/${maHD}/pay`, payload);
  return res.data;
}
