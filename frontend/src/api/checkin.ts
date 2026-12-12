import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';
import { MemberItem, MemberPackage } from './members';

export interface BranchOption {
  maCN: string;
  tenCN: string;
  diaChi: string;
}

export interface ActiveCheckinItem {
  maCheckIn: string;
  maHV: string;
  tenHV: string;
  soDienThoai: string;
  tenHang?: string;
  maCN: string;
  thoiGianVao: string;
  thoiGianRa?: string | null;
  cuaKiemSoat: string | null;
  maLeTan: string | null;
  maGoiDaMua: string;
}

export interface LookupCheckinResponse {
  member: MemberItem;
  packages: MemberPackage[];
  openCheckIn: {
    maCheckIn: string;
    maCN: string;
    thoiGianVao: string;
    cuaKiemSoat: string | null;
    maLeTan: string | null;
    maGoiDaMua: string;
  } | null;
  todayPtAppointments: Array<{
    maLichHen: string;
    maPT: string;
    maGoiDaMua: string;
    maCN: string;
    ngayTap: string;
    batDau: string;
    ketThuc: string;
    trangThai: string;
  }>;
  todayClassSessions: Array<{
    maBuoiHoc: string;
    maLopHoc: string;
    tenLop: string;
    tenPhong: string;
    maCN: string;
    tenHLV: string;
    ngayHoc: string;
    gioBatDau: string;
    gioKetThuc: string;
    trangThai: string;
  }>;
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

export async function fetchBranches() {
  const res = await apiClient.get<ApiSuccess<BranchOption[]>>('/checkin/branches');
  return res.data;
}

export async function lookupMemberForCheckin(q: string) {
  const res = await apiClient.get<ApiSuccess<LookupCheckinResponse>>('/checkin/lookup', {
    params: { q },
  });
  return res.data;
}

export async function fetchActiveCheckins(maCN?: string) {
  const res = await apiClient.get<ApiSuccess<ActiveCheckinItem[]>>('/checkin/active', {
    params: maCN ? { maCN } : undefined,
  });
  return res.data;
}

export async function fetchCheckinHistory(maCN?: string) {
  const res = await apiClient.get<ApiSuccess<ActiveCheckinItem[]>>('/checkin/history', {
    params: maCN ? { maCN } : undefined,
  });
  return res.data;
}

export async function submitCheckin(payload: {
  maHVHoacSdt: string;
  maCN?: string;
  maGoiDaMua: string;
  mode: 'COUNTER' | 'QR_GATE';
  cuaKiemSoat?: string;
  maLichHenPT?: string | null;
  maBuoiHoc?: string | null;
}) {
  const res = await apiClient.post<
    ApiSuccess<{
      maCheckIn: string;
      maSuDung: string;
      soBuoiConLai: number | null;
      trangThaiGoi: string;
    }>
  >('/checkin', payload);
  return res.data;
}

export async function submitCheckout(maCheckIn: string) {
  const res = await apiClient.post<ApiSuccess<{ maCheckIn: string; thoiGianRa: string }>>(
    `/checkin/${maCheckIn}/checkout`
  );
  return res.data;
}
