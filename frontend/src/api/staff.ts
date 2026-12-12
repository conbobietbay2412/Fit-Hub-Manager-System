import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';

export interface StaffMemberItem {
  maNV: string;
  tenNV: string;
  maVaiTro: string;
  maCN: string | null;
  soDienThoai: string;
  trangThai: string;
  luongCoBan?: string | number;
  mucHoaHongBuoi: string | number | null;
}

export interface AssignmentItem {
  maPhanCong: string;
  maNV: string;
  tenNV: string;
  maCN: string;
  ngayBatDau: string;
  ngayKetThuc: string | null;
  thoiDiemGhiNhan: string;
}

export interface CommissionItem {
  maBangHH: string;
  maHLV: string;
  tenHLV: string;
  maCN: string;
  thang: number;
  nam: number;
  soBuoiHoanThanh: number;
  tongHoaHong: string | number;
  ngayChot: string;
}

export interface HlvSessionItem {
  maBuoiHoc: string;
  maLopHoc: string;
  tenLop: string;
  maPhong: string;
  ngayHoc: string;
  gioBatDau: string;
  gioKetThuc: string;
  trangThai: string;
}

export interface HlvRatingItem {
  maDanhGia: string;
  maLichHen: string | null;
  maBuoiHoc: string | null;
  diemDanhGia: number;
  nhanXet: string | null;
  thoiGianDanhGia: string;
}

export async function fetchStaffData(params: { maCN?: string; thang?: number; nam?: number }) {
  const res = await apiClient.get<
    ApiSuccess<{
      staff: StaffMemberItem[];
      assignments: AssignmentItem[];
      commissions: CommissionItem[];
      mySessions: HlvSessionItem[];
      myRatings: HlvRatingItem[];
      branches: Array<{ maCN: string; tenCN: string }>;
    }>
  >('/staff', { params });
  return res.data;
}

export async function transferStaffBranch(payload: {
  maNV: string;
  maCNMoi: string;
  ngayHieuLuc: string;
}) {
  const res = await apiClient.post<ApiSuccess<{ maPhanCong: string }>>('/staff/transfer', payload);
  return res.data;
}

export async function closeMonthlyCommission(payload: { thang: number; nam: number }) {
  const res = await apiClient.post<
    ApiSuccess<
      Array<{
        maHLV: string;
        maCN: string;
        soBuoiHoanThanh: number;
        tongHoaHong: string | number;
      }>
    >
  >('/staff/commissions/close', payload);
  return res.data;
}
