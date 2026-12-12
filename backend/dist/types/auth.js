"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.mapVaiTroToRoleGroup = mapVaiTroToRoleGroup;
exports.mapRoleGroupToPgGroup = mapRoleGroupToPgGroup;
function mapVaiTroToRoleGroup(maVaiTro) {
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
function mapRoleGroupToPgGroup(roleGroup) {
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
