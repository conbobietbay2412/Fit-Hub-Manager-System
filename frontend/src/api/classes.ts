import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';
import { MemberPackage } from './members';

export interface ClassItem {
  maLopHoc: string;
  tenLop: string;
  maPhong: string;
  maCN: string;
  maDV: string;
  soLuongToiDa: number;
  soLuongDaDangKy: number;
  sucChua: number;
  ngayBatDau: string;
  ngayKetThuc: string;
}

export interface ClassSessionItem {
  maBuoiHoc: string;
  maLopHoc: string;
  tenLop: string;
  maPhong: string;
  tenPhong?: string;
  maCN?: string;
  maHLV?: string;
  tenHLV?: string;
  ngayHoc: string;
  gioBatDau: string;
  gioKetThuc: string;
  trangThai: string;
}

export interface RoomItem {
  maCN: string;
  tenCN: string;
  maPhong: string;
  tenPhong: string;
  loaiPhong: string;
  sucChua: number;
}

export async function fetchClassesData(maCN?: string) {
  const res = await apiClient.get<
    ApiSuccess<{
      classes: ClassItem[];
      sessions: ClassSessionItem[];
      rooms: RoomItem[];
      classServices: Array<{ maSPDV: string; tenSPDV: string; thoiHan: string | null }>;
      branches: Array<{ maCN: string; tenCN: string }>;
    }>
  >('/classes', { params: maCN ? { maCN } : undefined });
  return res.data;
}

export async function fetchMemberClassPackages(maHV: string) {
  const res = await apiClient.get<ApiSuccess<MemberPackage[]>>(`/classes/member-packages/${maHV}`);
  return res.data;
}

export async function createClass(payload: {
  tenLop: string;
  maPhong: string;
  maDV: string;
  soLuongToiDa: number;
  ngayBatDau: string;
  ngayKetThuc: string;
}) {
  const res = await apiClient.post<ApiSuccess<{ maLopHoc: string }>>('/classes', payload);
  return res.data;
}

export async function registerClass(payload: {
  maLopHoc: string;
  maGoiDaMua: string;
  ngayDangKy?: string;
}) {
  const res = await apiClient.post<ApiSuccess<{ maDangKy: string }>>('/classes/register', payload);
  return res.data;
}

export async function cancelClassRegistration(maDangKy: string) {
  const res = await apiClient.post<ApiSuccess<{ maDangKy: string; trangThai: string }>>(
    `/classes/registrations/${maDangKy}/cancel`
  );
  return res.data;
}

export async function transferClassRegistration(
  maDangKy: string,
  payload: { maLopHocMoi: string; ngayChuyen?: string }
) {
  const res = await apiClient.post<ApiSuccess<{ maDangKyCu: string; maDangKyMoi: string }>>(
    `/classes/registrations/${maDangKy}/transfer`,
    payload
  );
  return res.data;
}
