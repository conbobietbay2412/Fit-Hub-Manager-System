"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.mapPgError = mapPgError;
/**
 * Ánh xạ mã lỗi PostgreSQL (SQLSTATE) sang HTTP Status Code và thông báo tiếng Việt thân thiện.
 */
function mapPgError(err) {
    if (!err || typeof err !== 'object')
        return null;
    const pgErr = err;
    if (!pgErr.code)
        return null;
    switch (pgErr.code) {
        case '23505': // unique_violation
            return {
                statusCode: 409,
                code: 'UNIQUE_VIOLATION',
                message: pgErr.message || 'Dữ liệu bị trùng lặp (SĐT, CCCD, hoặc bản ghi đã tồn tại).',
                pgCode: pgErr.code,
            };
        case '23P01': // exclusion_violation (GiST)
            return {
                statusCode: 409,
                code: 'EXCLUSION_VIOLATION',
                message: pgErr.message ||
                    'Huấn luyện viên hoặc hội viên đã có lịch/phân công trùng khung thời gian này.',
                pgCode: pgErr.code,
            };
        case '23514': // check_violation
            return {
                statusCode: 400,
                code: 'CHECK_VIOLATION',
                message: pgErr.message || 'Vi phạm điều kiện nghiệp vụ (tồn kho, sĩ số hoặc thời gian không hợp lệ).',
                pgCode: pgErr.code,
            };
        case '23503': // foreign_key_violation
            return {
                statusCode: 400,
                code: 'FOREIGN_KEY_VIOLATION',
                message: pgErr.message || 'Dữ liệu tham chiếu không tồn tại hoặc đang được sử dụng.',
                pgCode: pgErr.code,
            };
        case '42501': // insufficient_privilege
            return {
                statusCode: 403,
                code: 'INSUFFICIENT_PRIVILEGE',
                message: pgErr.message || 'Tài khoản không có quyền thực hiện thao tác hoặc truy cập chi nhánh này.',
                pgCode: pgErr.code,
            };
        case 'P0002': // no_data_found
            return {
                statusCode: 404,
                code: 'NOT_FOUND',
                message: pgErr.message || 'Không tìm thấy dữ liệu yêu cầu.',
                pgCode: pgErr.code,
            };
        case 'P0001': // raise_exception from Stored Procedure / Trigger
            return {
                statusCode: 400,
                code: 'BUSINESS_RULE_VIOLATION',
                message: pgErr.message || 'Thao tác vi phạm quy tắc nghiệp vụ.',
                pgCode: pgErr.code,
            };
        default:
            return null;
    }
}
