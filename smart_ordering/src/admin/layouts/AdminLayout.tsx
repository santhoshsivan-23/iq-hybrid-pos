import React, { useState, useEffect } from 'react';
import { Outlet } from 'react-router-dom';
import Sidebar from './Sidebar';
import TopHeader from './TopHeader';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { useBusiness } from '@/shared/context/BusinessContext';
import '@/admin/admin.css';

export const AdminLayout: React.FC = () => {
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const { user } = useAdminAuth();
  const { businessId, setBusinessId } = useBusiness();

  // Automatically propagate user's business_id across all admin screens
  useEffect(() => {
    if (user?.business_id && user.business_id !== businessId) {
      setBusinessId(user.business_id);
    }
  }, [user?.business_id, businessId, setBusinessId]);

  return (
    <div className="admin-shell">
      <Sidebar isOpen={sidebarOpen} onClose={() => setSidebarOpen(false)} />
      
      <div className="admin-main">
        <TopHeader onToggleSidebar={() => setSidebarOpen(!sidebarOpen)} />
        <main className="admin-content">
          <Outlet />
        </main>
      </div>
    </div>
  );
};

export default AdminLayout;
