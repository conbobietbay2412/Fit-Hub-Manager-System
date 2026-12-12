import { ApiSuccess } from '../types/auth';
import { apiClient } from './client';
import { MemberPackage } from './members';

export interface PtAppointmentItem {
  maLichHen: string;
  maPT: string;
  maHV: string;
  tenHV: string;
  maGoiDaMua: string | null;
  maCN: string;
  ngayTap: string;
  batDau: string;
  ketThuc: string;
  trangThai: 'Đã đặt' | 'Đã hoàn thành' | 'Đã hủy' | 'Không đến lớp';
}

export async function fetchPtMeta(maCN?: string) {
  const res = await apiClient.get<
    ApiSuccess<{
      branches: Array<{ maCN: string; tenCN: string }>;
      pts: Array<{ maNV: string; tenNV?: string; maCN: string | null }>;
    }>
  >('/pt-schedule/meta', { params: maCN ? { maCN } : undefined });
  return res.data;
}

export async function fetchMemberPtPackages(maHV: string) {
  const res = await apiClient.get<ApiSuccess<MemberPackage[]>>(
    `/pt-schedule/member-packages/${maHV}`
  );
  return res.data;
}

export async function fetchPtAppointments(params: {
  maCN?: string;
  maPT?: string;
  ngay?: string;
  trangThai?: string;
  q?: string;
}) {
  const res = await apiClient.get<ApiSuccess<PtAppointmentItem[]>>('/pt-schedule', { params });
  return res.data;
}

export async function bookPtAppointment(payload: {
  maHV: string;
  maGoiDaMua: string;
  maPT: string;
  maCN?: string;
  ngayTap: string;
  batDau: string;
  ketThuc: string;
}) {
  const res = await apiClient.post<ApiSuccess<{ maLichHen: string }>>('/pt-schedule', payload);
  return res.data;
}

export async function cancelPtAppointment(maLichHen: string) {
  const res = await apiClient.post<ApiSuccess<{ maLichHen: string; trangThai: string }>>(
    `/pt-schedule/${maLichHen}/cancel`
  );
  return res.data;
}

export async function completePtAppointment(maLichHen: string) {
  const res = await apiClient.post<ApiSuccess<{ maLichHen: string; trangThai: string }>>(
    `/pt-schedule/${maLichHen}/complete`
  );
  return res.data;
}
