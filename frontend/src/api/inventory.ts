import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';

export interface InventoryLotItem {
  maCN: string;
  maLo: string;
  maSP: string;
  tenSPDV: string;
  hanSuDung: string | null;
  soLuongTon: number;
  laLoDangBan: boolean;
  tinhTrangHsd: 'Không HSD' | 'Đã hết hạn' | 'Sắp hết hạn' | 'Còn hạn';
}

export interface ProductOption {
  maSPDV: string;
  tenSPDV: string;
  tenDanhMuc: string;
  giaNiemYet: string | number;
}

export async function fetchInventoryData(params: { maCN?: string; q?: string; onlyActive?: boolean }) {
  const res = await apiClient.get<
    ApiSuccess<{
      stock: InventoryLotItem[];
      products: ProductOption[];
      branches: Array<{ maCN: string; tenCN: string }>;
    }>
  >('/inventory', {
    params: {
      maCN: params.maCN,
      q: params.q || undefined,
      onlyActive: params.onlyActive ? 'true' : undefined,
    },
  });
  return res.data;
}

export async function importStockBatch(payload: {
  maCNNhap?: string;
  ngayNhap: string;
  items: Array<{ MaSP: string; SoLuongNhap: number; NgaySanXuat: string; HanSuDung?: string | null }>;
}) {
  const res = await apiClient.post<ApiSuccess<{ maPhieu: string }>>('/inventory/import', payload);
  return res.data;
}

export async function transferStockBatch(payload: {
  maCNXuat?: string;
  maCNNhan: string;
  ngayDieuChuyen: string;
  items: Array<{ MaLo: string; SoLuong: number }>;
}) {
  const res = await apiClient.post<ApiSuccess<{ maPhieuDieuChuyen: string }>>(
    '/inventory/transfer',
    payload
  );
  return res.data;
}
