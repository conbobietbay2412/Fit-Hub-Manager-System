export type RoleGroup = 'QLT' | 'QLCN' | 'LETAN' | 'HLV' | 'NVBH';

export interface JwtUserPayload {
  maNV: string;
  tenNV: string;
  maVaiTro: string;
  roleGroup: RoleGroup;
  maCN: string | null;
  pgRole: string;
}

export function mapVaiTroToRoleGroup(maVaiTro: string): RoleGroup {
  switch (maVaiTro) {
    case 'QLT':
      return 'QLT';
    case 'QLCN':
      return 'QLCN';
    case 'LETAN':
      return 'LETAN';
    case 'GYM':
    case 'YOGA':
    case 'GROUPX':
      return 'HLV';
    case 'NVBH':
      return 'NVBH';
    default:
      throw new Error(`Mã vai trò không hợp lệ: ${maVaiTro}`);
  }
}

export function mapRoleGroupToPgGroup(roleGroup: RoleGroup): string {
  switch (roleGroup) {
    case 'QLT':
      return 'qlt';
    case 'QLCN':
      return 'qlcn';
    case 'LETAN':
      return 'letan';
    case 'HLV':
      return 'hlv';
    case 'NVBH':
      return 'nvbh';
  }
}
