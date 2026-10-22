import React from 'react';
import { BrowserRouter, Routes, Route } from 'react-router-dom';
import { BusinessProvider } from '@/shared/context/BusinessContext';
import { AdminAuthProvider } from '@/admin/context/AdminAuthContext';
import AdminRoutes from '@/admin/AdminRoutes';
import { SuperAdminAuthProvider } from '@/superadmin/context/SuperAdminAuthContext';
import SuperAdminRoutes from '@/superadmin/SuperAdminRoutes';
import CustomerApp from '@/customer/CustomerApp';
import OfflineBanner from '@/shared/components/OfflineBanner';

export const RootRouter: React.FC = () => {
  return (
    <BusinessProvider>
      <BrowserRouter>
        <OfflineBanner />
        <Routes>
          {/* Dedicated Super Admin Panel routes */}
          <Route
            path="/superadmin/*"
            element={
              <SuperAdminAuthProvider>
                <SuperAdminRoutes />
              </SuperAdminAuthProvider>
            }
          />

          {/* Customer Admin Panel routes */}
          <Route
            path="/admin/*"
            element={
              <AdminAuthProvider>
                <AdminRoutes />
              </AdminAuthProvider>
            }
          />

          {/* Customer Smart Ordering flow (supports /table/:tableId and base /) */}
          <Route path="/table/:tableId" element={<CustomerApp />} />
          <Route path="/*" element={<CustomerApp />} />
        </Routes>
      </BrowserRouter>
    </BusinessProvider>
  );
};

export default RootRouter;
