import React from 'react';
import { Routes, Route, Navigate } from 'react-router-dom';
import AdminLayout from './layouts/AdminLayout';
import ProtectedRoute from './pages/auth/ProtectedRoute';
import AdminLogin from './pages/auth/AdminLogin';
import Dashboard from './pages/dashboard/Dashboard';
import TablesManagement from './pages/tables/TablesManagement';
import ProductInventory from './pages/products/ProductInventory';
import CategoryManagement from './pages/categories/CategoryManagement';
import CustomerManagement from './pages/customers/CustomerManagement';
import TerminalManagement from './pages/terminals/TerminalManagement';
import UserManagement from './pages/users/UserManagement';
import PaymentMethods from './pages/payments/PaymentMethods';
import SuperAdminDashboard from './pages/superadmin/SuperAdminDashboard';
import SuperAdminLogin from './pages/superadmin/SuperAdminLogin';
import EmailSettings from './pages/superadmin/EmailSettings';

export const AdminRoutes: React.FC = () => {
  return (
    <Routes>
      {/* Public Auth Routes */}
      <Route path="login" element={<AdminLogin />} />
      <Route path="superadmin/login" element={<SuperAdminLogin />} />

      {/* Protected Admin Shell Routes */}
      <Route
        element={
          <ProtectedRoute>
            <AdminLayout />
          </ProtectedRoute>
        }
      >
        <Route index element={<Navigate to="dashboard" replace />} />
        <Route path="dashboard" element={<Dashboard />} />
        <Route path="tables" element={<TablesManagement />} />
        <Route path="products" element={<ProductInventory />} />
        <Route path="categories" element={<CategoryManagement />} />
        <Route path="customers" element={<CustomerManagement />} />
        <Route path="terminals" element={<TerminalManagement />} />
        <Route path="users" element={<UserManagement />} />
        <Route path="payments" element={<PaymentMethods />} />
        <Route path="email-settings" element={<EmailSettings />} />
        <Route path="superadmin" element={<SuperAdminDashboard />} />
      </Route>

      {/* Fallback */}
      <Route path="*" element={<Navigate to="dashboard" replace />} />
    </Routes>
  );
};

export default AdminRoutes;
