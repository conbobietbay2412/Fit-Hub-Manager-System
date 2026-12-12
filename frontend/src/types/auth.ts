export type RoleGroup = 'QLT' | 'QLCN' | 'LETAN' | 'HLV' | 'NVBH';

export interface AuthUser {
  maNV: string;
  tenNV: string;
  maVaiTro: string;
  roleGroup: RoleGroup;
  maCN: string | null;
  pgRole: string;
}

export interface DemoAccount {
  tenDangNhap: string;
  maNV: string;
  tenNV: string;
  maVaiTro: string;
  roleGroup: RoleGroup;
  maCN: string | null;
}

export interface ApiSuccess<T> {
  success: true;
  data: T;
  meta?: {
    executionTimeMs?: number;
  };
}

export interface ApiError {
  success: false;
  error: {
    code: string;
    pgCode?: string;
    message: string;
  };
}
