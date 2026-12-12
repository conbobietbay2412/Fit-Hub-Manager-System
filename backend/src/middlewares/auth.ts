import { FastifyReply, FastifyRequest } from 'fastify';
import { JwtUserPayload, RoleGroup } from '../types/auth';

declare module '@fastify/jwt' {
  interface FastifyJWT {
    payload: JwtUserPayload;
    user: JwtUserPayload;
  }
}

export async function authenticate(request: FastifyRequest, reply: FastifyReply) {
  try {
    await request.jwtVerify();
  } catch {
    return reply.status(401).send({
      success: false,
      error: {
        code: 'UNAUTHORIZED',
        message: 'Phiên đăng nhập không hợp lệ hoặc đã hết hạn.',
      },
    });
  }
}

export function requireRoles(...allowedRoles: RoleGroup[]) {
  return async (request: FastifyRequest, reply: FastifyReply) => {
    await authenticate(request, reply);
    if (reply.sent) return;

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
