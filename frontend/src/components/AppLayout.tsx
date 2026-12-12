import {
  BarChart3,
  CalendarClock,
  Dumbbell,
  LayoutDashboard,
  LogOut,
  Package,
  QrCode,
  ShoppingCart,
  UserCheck,
  Users,
  Wallet,
} from 'lucide-react';
import React from 'react';
import { NavLink, Outlet, useNavigate } from 'react-router-dom';
import { useAuth } from '../stores/auth-context';
import { RoleGroup } from '../types/auth';

interface NavItem {
  to: string;
  label: string;
  icon: React.ComponentType<{ className?: string }>;
  roles: RoleGroup[];
}

const NAV_ITEMS: NavItem[] = [
  { to: '/dashboard', label: 'Tổng quan', icon: LayoutDashboard, roles: ['QLT', 'QLCN', 'LETAN', 'HLV', 'NVBH'] },
  { to: '/checkin', label: 'Check-in QR', icon: QrCode, roles: ['QLT', 'QLCN', 'LETAN'] },
  { to: '/members', label: 'Hội viên', icon: Users, roles: ['QLT', 'QLCN', 'LETAN', 'NVBH'] },
  { to: '/pos', label: 'Bán hàng POS', icon: ShoppingCart, roles: ['QLT', 'QLCN', 'NVBH'] },
  { to: '/pt-schedule', label: 'Lịch PT 1:1', icon: CalendarClock, roles: ['QLT', 'QLCN', 'LETAN', 'HLV'] },
  { to: '/classes', label: 'Lớp học', icon: Dumbbell, roles: ['QLT', 'QLCN', 'LETAN', 'HLV'] },
  { to: '/inventory', label: 'Kho & Lô FEFO', icon: Package, roles: ['QLT', 'QLCN', 'NVBH'] },
  { to: '/staff-commission', label: 'Nhân sự & Hoa hồng', icon: Wallet, roles: ['QLT', 'QLCN', 'HLV'] },
  { to: '/reports', label: 'Báo cáo OLAP', icon: BarChart3, roles: ['QLT', 'QLCN'] },
];

const ROLE_BADGE: Record<RoleGroup, string> = {
  QLT: 'bg-purple-100 text-purple-800',
  QLCN: 'bg-blue-100 text-blue-800',
  LETAN: 'bg-emerald-100 text-emerald-800',
  HLV: 'bg-amber-100 text-amber-800',
  NVBH: 'bg-rose-100 text-rose-800',
};

export function AppLayout() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();

  if (!user) return null;

  const visibleNav = NAV_ITEMS.filter((item) => item.roles.includes(user.roleGroup));

  const handleLogout = () => {
    logout();
    navigate('/login');
  };

  return (
    <div className="flex min-h-screen bg-slate-50">
      {/* Sidebar */}
      <aside className="flex w-64 flex-col border-r border-slate-200 bg-white">
        <div className="flex h-16 items-center gap-2.5 border-b border-slate-200 px-5">
          <div className="flex h-9 w-9 items-center justify-center rounded-lg bg-indigo-600 text-white">
            <Dumbbell className="h-5 w-5" />
          </div>
          <div>
            <div className="text-sm font-bold text-slate-900">FitLife Hub</div>
            <div className="text-xs text-slate-500">Chuỗi 12 Chi nhánh</div>
          </div>
        </div>

        <nav className="flex-1 space-y-1 p-3">
          {visibleNav.map((item) => {
            const Icon = item.icon;
            return (
              <NavLink
                key={item.to}
                to={item.to}
                className={({ isActive }) =>
                  `flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors ${
                    isActive
                      ? 'bg-indigo-50 text-indigo-700'
                      : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900'
                  }`
                }
              >
                <Icon className="h-4 w-4 shrink-0" />
                <span>{item.label}</span>
              </NavLink>
            );
          })}
        </nav>

        <div className="border-t border-slate-200 p-4">
          <div className="mb-3 flex items-start gap-2.5">
            <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-slate-100 text-slate-600">
              <UserCheck className="h-4 w-4" />
            </div>
            <div className="min-w-0 flex-1">
              <div className="truncate text-sm font-semibold text-slate-900">{user.tenNV}</div>
              <div className="mt-0.5 flex flex-wrap items-center gap-1.5">
                <span className={`rounded px-1.5 py-0.5 text-[11px] font-semibold ${ROLE_BADGE[user.roleGroup]}`}>
                  {user.roleGroup}
                </span>
                <span className="text-xs text-slate-500">
                  {user.maCN ? user.maCN : 'Toàn chuỗi'}
                </span>
              </div>
              <div className="mt-1 truncate font-mono text-[11px] text-slate-400">
                pg: {user.pgRole}
              </div>
            </div>
          </div>
          <button
            onClick={handleLogout}
            className="flex w-full items-center justify-center gap-2 rounded-lg border border-slate-200 px-3 py-1.5 text-xs font-medium text-slate-600 hover:bg-slate-100"
          >
            <LogOut className="h-3.5 w-3.5" />
            Đăng xuất
          </button>
        </div>
      </aside>

      {/* Main Content */}
      <div className="flex flex-1 flex-col">
        <header className="flex h-16 items-center justify-between border-b border-slate-200 bg-white px-6">
          <div className="text-sm text-slate-500">
            Mã NV: <span className="font-mono font-medium text-slate-800">{user.maNV}</span>
            {' · '}
            Vai trò DB: <span className="font-mono font-medium text-slate-800">{user.maVaiTro}</span>
          </div>
          <div className="text-xs text-slate-400">PostgreSQL 16 · Security-Barrier &amp; Role Isolation</div>
        </header>

        <main className="flex-1 p-6">
          <Outlet />
        </main>
      </div>
    </div>
  );
}
