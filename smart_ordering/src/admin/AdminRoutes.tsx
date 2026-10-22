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
export const AdminRoutes: React.FC = () => {
  return (
    <Routes>
      {/* Public Auth Routes */}
      <Route path="login" element={<AdminLogin />} />

      {/* Legacy redirects to dedicated Super Admin URL */}
      <Route path="superadmin/login" element={<Navigate to="/superadmin/login" replace />} />
      <Route path="superadmin" element={<Navigate to="/superadmin/dashboard" replace />} />
      <Route path="email-settings" element={<Navigate to="/superadmin/email-settings" replace />} />

      {/* Protected Customer Admin Shell Routes */}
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
      </Route>

      {/* Fallback */}
      <Route path="*" element={<Navigate to="dashboard" replace />} />
    </Routes>
  );
};

export default AdminRoutes;
