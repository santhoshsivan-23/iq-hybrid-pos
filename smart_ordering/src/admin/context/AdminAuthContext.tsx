import React, { createContext, useContext, useState, useEffect } from 'react';
import { User, AdminSession } from '@/types';
import { authService } from '@/services/authService';

interface AdminAuthContextType {
  user: User | null;
  token: string | null;
  loading: boolean;
  isAuthenticated: boolean;
  isAdmin: boolean;
  isSuperAdmin: boolean;
  login: (identifier: string, password: string) => Promise<AdminSession>;
  logout: () => Promise<void>;
  setUser: React.Dispatch<React.SetStateAction<User | null>>;
}

const AdminAuthContext = createContext<AdminAuthContextType | undefined>(undefined);

export const AdminAuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [user, setUser] = useState<User | null>(() => {
    const session = authService.getStoredSession();
    return session ? session.user : null;
  });
  const [token, setToken] = useState<string | null>(() => {
    const session = authService.getStoredSession();
    return session ? session.token : null;
  });
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    // Listen to Firebase auth state
    const unsubscribe = authService.onAuthStateChanged(async (fbUser) => {
      if (fbUser) {
        const stored = authService.getStoredSession();
        if (stored && stored.user && stored.user.business_id) {
          setUser(stored.user);
          setToken(stored.token);
          localStorage.setItem('smart_ordering_business_id', stored.user.business_id);
        } else {
          // If stored session missing or lacks business_id, resolve from Firestore
          const idToken = await fbUser.getIdToken();
          const email = fbUser.email || '';
          const resolvedUser = await authService.resolveUserProfile(fbUser, email || 'admin');
          setUser(resolvedUser);
          setToken(idToken);
          localStorage.setItem('smart_ordering_business_id', resolvedUser.business_id);
          localStorage.setItem('pos_portal_session', JSON.stringify({ token: idToken, user: resolvedUser }));
        }
      } else {
        const stored = authService.getStoredSession();
        if (!stored) {
          setUser(null);
          setToken(null);
        }
      }
      setLoading(false);
    });

    return () => unsubscribe();
  }, []);

  const login = async (identifier: string, password: string): Promise<AdminSession> => {
    setLoading(true);
    try {
      const session = await authService.login(identifier, password);
      setUser(session.user);
      setToken(session.token);
      return session;
    } finally {
      setLoading(false);
    }
  };

  const logout = async (): Promise<void> => {
    setLoading(true);
    try {
      await authService.logout();
      setUser(null);
      setToken(null);
    } finally {
      setLoading(false);
    }
  };

  const isAuthenticated = Boolean(user && token);
  const isAdmin = user?.role === 'Admin' || user?.role === 'Owner';
  const isSuperAdmin = (user as any)?.is_super_admin === true || user?.role === 'Owner';

  return (
    <AdminAuthContext.Provider
      value={{
        user,
        token,
        loading,
        isAuthenticated,
        isAdmin,
        isSuperAdmin,
        login,
        logout,
        setUser,
      }}
    >
      {children}
    </AdminAuthContext.Provider>
  );
};

export function useAdminAuth(): AdminAuthContextType {
  const context = useContext(AdminAuthContext);
  if (!context) {
    throw new Error('useAdminAuth must be used within an AdminAuthProvider');
  }
  return context;
}

export default AdminAuthContext;
