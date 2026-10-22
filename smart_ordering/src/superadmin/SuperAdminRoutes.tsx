import React from 'react';
import { Routes, Route, Navigate } from 'react-router-dom';
import SuperAdminLayout from './layouts/SuperAdminLayout';
import SuperAdminProtectedRoute from './pages/SuperAdminProtectedRoute';
import SuperAdminLogin from './pages/SuperAdminLogin';
import SuperAdminRegister from './pages/SuperAdminRegister';
import SuperAdminDashboard from './pages/SuperAdminDashboard';
import SuperAdminBusinesses from './pages/SuperAdminBusinesses';
import SuperAdminEmailSettings from './pages/SuperAdminEmailSettings';
import SuperAdminOAuthCallback from './pages/SuperAdminOAuthCallback';

export const SuperAdminRoutes: React.FC = () => {
  return (
    <Routes>
      {/* Public Super Admin Auth Routes */}
      <Route path="login" element={<SuperAdminLogin />} />
      <Route path="register" element={<SuperAdminRegister />} />
      <Route path="oauth-callback" element={<SuperAdminOAuthCallback />} />

      {/* Protected Super Admin Shell Routes */}
      <Route
        element={
          <SuperAdminProtectedRoute>
            <SuperAdminLayout />
          </SuperAdminProtectedRoute>
        }
      >
        <Route index element={<Navigate to="dashboard" replace />} />
        <Route path="dashboard" element={<SuperAdminDashboard />} />
        <Route path="businesses" element={<SuperAdminBusinesses />} />
        <Route path="email-settings" element={<SuperAdminEmailSettings />} />
      </Route>

      {/* Fallback to Super Admin Dashboard */}
      <Route path="*" element={<Navigate to="dashboard" replace />} />
    </Routes>
  );
};

export default SuperAdminRoutes;
