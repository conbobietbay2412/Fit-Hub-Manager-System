import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import React from 'react';
import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom';
import { AppLayout } from './components/AppLayout';
import { CheckinPage } from './pages/CheckinPage';
import { ClassesPage } from './pages/ClassesPage';
import { DashboardPage } from './pages/DashboardPage';
import { InventoryPage } from './pages/InventoryPage';
import { LoginPage } from './pages/LoginPage';
import { MembersPage } from './pages/MembersPage';
import { POSPage } from './pages/POSPage';
import { PtSchedulePage } from './pages/PtSchedulePage';
import { ReportsPage } from './pages/ReportsPage';
import { StaffCommissionPage } from './pages/StaffCommissionPage';
import { AuthProvider, useAuth } from './stores/auth-context';
import { RoleGroup } from './types/auth';

const queryClient = new QueryClient();

function ProtectedRoute({
  children,
  roles,
}: {
  children: React.ReactNode;
  roles?: RoleGroup[];
}) {
  const { user, token } = useAuth();
  if (!token || !user) {
    return <Navigate to="/login" replace />;
  }
  if (roles && !roles.includes(user.roleGroup)) {
    return <Navigate to="/dashboard" replace />;
  }
  return <>{children}</>;
}

export function App() {
  return (
    <QueryClientProvider client={queryClient}>
      <AuthProvider>
        <BrowserRouter>
          <Routes>
            <Route path="/login" element={<LoginPage />} />
            <Route
              path="/"
              element={
                <ProtectedRoute>
                  <AppLayout />
                </ProtectedRoute>
              }
            >
              <Route index element={<Navigate to="/dashboard" replace />} />
              <Route path="dashboard" element={<DashboardPage />} />
              <Route
                path="checkin"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN', 'LETAN']}>
                    <CheckinPage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="members"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN', 'LETAN', 'NVBH']}>
                    <MembersPage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="pos"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN', 'NVBH']}>
                    <POSPage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="pt-schedule"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN', 'LETAN', 'HLV']}>
                    <PtSchedulePage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="classes"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN', 'LETAN', 'HLV']}>
                    <ClassesPage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="inventory"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN', 'NVBH']}>
                    <InventoryPage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="staff-commission"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN', 'HLV']}>
                    <StaffCommissionPage />
                  </ProtectedRoute>
                }
              />
              <Route
                path="reports"
                element={
                  <ProtectedRoute roles={['QLT', 'QLCN']}>
                    <ReportsPage />
                  </ProtectedRoute>
                }
              />
            </Route>
            <Route path="*" element={<Navigate to="/dashboard" replace />} />
          </Routes>
        </BrowserRouter>
      </AuthProvider>
    </QueryClientProvider>
  );
}

export default App;
