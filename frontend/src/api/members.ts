import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';

export interface MemberItem {
  maHV: string;
  tenHV: string;
  soDienThoai: string;
  gioiTinh: 'Nam' | 'Nữ';
  maHangHienTai: string;
  tenHang: string;
  tongDiem: number;
  ngayDangKy: string;
  lanCheckInCuoi: string | null;
}

export interface MemberPackage {
  maGoiDaMua: string;
  maHD: string;
  maDV: string;
  tenSPDV: string;
  thoiHan: string | null;
  soBuoi: number | null;
  hinhThucSuDung: 'Gym tự tập' | 'Lớp cố định' | 'Kèm PT 1:1';
  maCNMua: string;
  ngayKichHoat: string | null;
  ngayHetHan: string | null;
  soBuoiConLai: number | null;
  trangThai: 'Chưa kích hoạt' | 'Đang dùng' | 'Hết hạn' | 'Đã dùng hết';
}

export interface RankHistoryItem {
  maHang: string;
  tenHang: string;
  diemToiThieu: number;
  ngayDatHang: string;
}

export interface MemberDetailResponse {
  member: MemberItem;
  packages: MemberPackage[];
  rankHistory: RankHistoryItem[];
  recentCheckins: Array<{
    maCheckIn: string;
    maCN: string;
    thoiGianVao: string;
    thoiGianRa: string | null;
    cuaKiemSoat: string | null;
    maLeTan: string | null;
    maGoiDaMua: string;
  }>;
}

export interface RegisterMemberPayload {
  tenHV: string;
  soDienThoai: string;
  cccd: string;
  gioiTinh: 'Nam' | 'Nữ';
  email?: string;
  ngaySinh?: string;
}

export async function fetchMembers(params: { q?: string; hang?: string; page: number; limit: number }) {
  const res = await apiClient.get<
    ApiSuccess<{ items: MemberItem[]; total: number; page: number; limit: number }>
  >('/members', { params });
  return res.data;
}

export async function fetchMemberDetail(maHV: string) {
  const res = await apiClient.get<ApiSuccess<MemberDetailResponse>>(`/members/${maHV}`);
  return res.data;
}

export async function registerMember(payload: RegisterMemberPayload) {
  const res = await apiClient.post<
    ApiSuccess<{ maHV: string; tenHV: string; maHangHienTai: string; ngayDangKy: string }>
  >('/members', payload);
  return res.data;
}

export async function activateMemberPackage(maGoiDaMua: string, ngayKichHoat?: string) {
  const res = await apiClient.post<
    ApiSuccess<{ maGoiDaMua: string; ngayKichHoat: string; ngayHetHan: string; trangThai: string }>
  >(`/members/packages/${maGoiDaMua}/activate`, ngayKichHoat ? { ngayKichHoat } : {});
  return res.data;
}
