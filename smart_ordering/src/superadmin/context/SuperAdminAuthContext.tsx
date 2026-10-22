import React, { createContext, useContext, useState, useEffect } from 'react';
import { superAdminService, SuperAdminUser, SuperAdminSession } from '@/services/superAdminService';

interface SuperAdminAuthContextType {
  superAdmin: SuperAdminUser | null;
  token: string | null;
  loading: boolean;
  isAuthenticated: boolean;
  login: (credentials: { username?: string; password?: string; master_key?: string }) => Promise<SuperAdminSession>;
  register: (data: { secret_key: string; username: string; email?: string; password: string }) => Promise<any>;
  logout: () => void;
}

const SuperAdminAuthContext = createContext<SuperAdminAuthContextType | undefined>(undefined);

export const SuperAdminAuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [session, setSession] = useState<SuperAdminSession | null>(() => {
    return superAdminService.getStoredSession();
  });
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    const stored = superAdminService.getStoredSession();
    if (stored) {
      setSession(stored);
    }
  }, []);

  const login = async (credentials: { username?: string; password?: string; master_key?: string }) => {
    setLoading(true);
    try {
      const sess = await superAdminService.loginSuperAdmin(credentials);
      setSession(sess);
      return sess;
    } finally {
      setLoading(false);
    }
  };

  const register = async (data: { secret_key: string; username: string; email?: string; password: string }) => {
    setLoading(true);
    try {
      return await superAdminService.registerSuperAdmin(data);
    } finally {
      setLoading(false);
    }
  };

  const logout = () => {
    superAdminService.clearStoredSession();
    setSession(null);
  };

  const isAuthenticated = Boolean(session?.token && session?.admin);

  return (
    <SuperAdminAuthContext.Provider
      value={{
        superAdmin: session?.admin || null,
        token: session?.token || null,
        loading,
        isAuthenticated,
        login,
        register,
        logout,
      }}
    >
      {children}
    </SuperAdminAuthContext.Provider>
  );
};

export const useSuperAdminAuth = () => {
  const context = useContext(SuperAdminAuthContext);
  if (!context) {
    throw new Error('useSuperAdminAuth must be used within a SuperAdminAuthProvider');
  }
  return context;
};

export default SuperAdminAuthContext;
