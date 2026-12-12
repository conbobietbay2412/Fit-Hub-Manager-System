"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.authenticate = authenticate;
exports.requireRoles = requireRoles;
async function authenticate(request, reply) {
    try {
        await request.jwtVerify();
    }
    catch {
        return reply.status(401).send({
            success: false,
            error: {
                code: 'UNAUTHORIZED',
                message: 'Phiên đăng nhập không hợp lệ hoặc đã hết hạn.',
            },
        });
    }
}
function requireRoles(...allowedRoles) {
    return async (request, reply) => {
        await authenticate(request, reply);
        if (reply.sent)
            return;
        const user = request.user;
        if (!allowedRoles.includes(user.roleGroup)) {
            return reply.status(403).send({
                success: false,
                error: {
                    code: 'FORBIDDEN',
                    message: `Vai trò ${user.roleGroup} không được phép truy cập chức năng này.`,
                },
            });
        }
    };
}
