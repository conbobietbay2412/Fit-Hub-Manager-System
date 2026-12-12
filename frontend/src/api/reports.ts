import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';

export interface ReportsOverviewData {
  kpi: {
    tongHoaDon: string | number;
    tongGoc: string | number;
    tongGiamGia: string | number;
    doanhThuThucThu: string | number;
  };
  revenueByBranch: Array<{
    maCN: string;
    soHoaDon: string | number;
    tongGoc: string | number;
    tongGiamGia: string | number;
    doanhThuThucThu: string | number;
  }>;
  revenueByMonth: Array<{
    thang: string;
    tongGoc: string | number;
    doanhThuThucThu: string | number;
  }>;
  hourlyTraffic: Array<{
    khungGio: number;
    soLuot: string | number;
  }>;
  topProducts: Array<{
    maSPDV: string;
    tenSPDV: string;
    loai: string;
    tongSoLuong: string | number;
    tongDoanhThuGoc: string | number;
    soHoaDon: string | number;
  }>;
  ptCommissions: Array<{
    thang: string;
    maCN: string;
    maPT: string;
    soBuoiHoanThanh: string | number;
    tongDiemDanhGia: string | number;
    soLuotDanhGia: string | number;
    diemTrungBinh: string | number | null;
  }>;
  churnAlerts: Array<{
    maHV: string;
    tenHV: string;
    soDienThoai: string;
    tenHang: string;
    lanCheckInCuoi: string | null;
    maGoiDaMua: string;
    tenSPDV: string;
    ngayHetHan: string | null;
    soBuoiConLai: number | null;
    soNgayConLai: number | null;
    soNgayChuaTap: number | null;
  }>;
  classCapacity: Array<{
    maLopHoc: string;
    tenLop: string;
    maCN: string;
    soLuongDaDangKy: number;
    soLuongToiDa: number;
    tyLeLapDay: string | number | null;
  }>;
  branches: Array<{ maCN: string; tenCN: string }>;
}

export async function fetchReportsOverview(params: { maCN?: string; from?: string; to?: string }) {
  const res = await apiClient.get<ApiSuccess<ReportsOverviewData>>('/reports/overview', {
    params,
  });
  return res.data;
}

export async function refreshMaterializedViews(mv?: 'kb5' | 'kb6' | 'kb7' | 'kb8') {
  const res = await apiClient.post<
    ApiSuccess<Array<{ mv: string; soDong: string | number; thoiGianMs: string | number }>>
  >('/reports/refresh', mv ? { mv } : {});
  return res.data;
}
