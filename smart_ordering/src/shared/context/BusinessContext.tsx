import React, { createContext, useContext, useState, useEffect, useCallback } from 'react';
import { DEFAULT_BUSINESS_ID, db } from '@/config/firebase';
import { doc, getDoc } from 'firebase/firestore';

export interface BusinessContextType {
  businessId: string;
  setBusinessId: (id: string) => void;
  businessName: string;
  setBusinessName: (name: string) => void;
  getCollectionPath: (collectionName: string) => string;
}

const BusinessContext = createContext<BusinessContextType | undefined>(undefined);

function detectBusinessId(): string {
  if (typeof window === 'undefined') return DEFAULT_BUSINESS_ID;

  // 1. Logged-in Admin Session check (ensures logged-in business ID is loaded immediately)
  try {
    const portalSession = localStorage.getItem('pos_portal_session');
    if (portalSession) {
      const parsed = JSON.parse(portalSession);
      if (parsed?.user?.business_id) return String(parsed.user.business_id);
    }
  } catch {
    // ignore
  }

  // 2. Direct business ID in LocalStorage
  const stored = localStorage.getItem('smart_ordering_business_id');
  if (stored && stored.trim()) return stored.trim();

  // 3. Customer URL Query Param: ?businessId=100 or ?bid=100
  const params = new URLSearchParams(window.location.search);
  const paramBid = params.get('businessId') || params.get('bid') || params.get('tenantId');
  if (paramBid && paramBid.trim()) {
    const clean = paramBid.trim();
    localStorage.setItem('smart_ordering_business_id', clean);
    return clean;
  }

  return DEFAULT_BUSINESS_ID;
}

export const BusinessProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [businessId, setBusinessIdState] = useState<string>(detectBusinessId);
  const [businessName, setBusinessName] = useState<string>('IQ Restaurant');

  const setBusinessId = useCallback((id: string) => {
    const clean = id.trim();
    if (clean) {
      setBusinessIdState((prev) => (prev === clean ? prev : clean));
      localStorage.setItem('smart_ordering_business_id', clean);
    }
  }, []);

  // Load business name from Firestore profile
  useEffect(() => {
    async function loadBusinessInfo() {
      try {
        const docRef = doc(db, 'businesses', businessId, 'settings', 'business_profile');
        const snap = await getDoc(docRef);
        if (snap.exists() && snap.data().store_name) {
          setBusinessName(snap.data().store_name);
        }
      } catch (err) {
        // Fallback default name
      }
    }
    loadBusinessInfo();
  }, [businessId]);

  const getCollectionPath = useCallback((collectionName: string): string => {
    return `businesses/${businessId}/${collectionName}`;
  }, [businessId]);

  return (
    <BusinessContext.Provider
      value={{
        businessId,
        setBusinessId,
        businessName,
        setBusinessName,
        getCollectionPath,
      }}
    >
      {children}
    </BusinessContext.Provider>
  );
};

export function useBusiness(): BusinessContextType {
  const context = useContext(BusinessContext);
  if (!context) {
    throw new Error('useBusiness must be used within a BusinessProvider');
  }
  return context;
}

export default BusinessContext;
