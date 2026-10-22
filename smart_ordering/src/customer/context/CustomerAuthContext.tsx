import React, { createContext, useContext, useState, useEffect } from 'react';
import { doc, getDoc, setDoc, serverTimestamp } from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { Customer } from '@/types';
import { customerService } from '@/services/customerService';

interface CustomerAuthContextType {
  customer: Customer | null;
  token: string | null;
  registerWithPassword: boolean;
  loginCustomer: (phone: string, password?: string) => Promise<Customer>;
  registerCustomer: (name: string, phone: string, password?: string) => Promise<Customer>;
  logoutCustomer: () => void;
  setCustomer: React.Dispatch<React.SetStateAction<Customer | null>>;
}

const CustomerAuthContext = createContext<CustomerAuthContextType | undefined>(undefined);

export const CustomerAuthProvider: React.FC<{ children: React.ReactNode; businessId?: string }> = ({
  children,
  businessId = DEFAULT_BUSINESS_ID,
}) => {
  const [customer, setCustomer] = useState<Customer | null>(() => {
    try {
      const stored = localStorage.getItem('smart_ordering_customer');
      return stored ? JSON.parse(stored) : null;
    } catch {
      return null;
    }
  });

  const [token, setToken] = useState<string | null>(() => {
    return localStorage.getItem('smart_ordering_token') || null;
  });

  const [registerWithPassword, setRegisterWithPassword] = useState(false);

  useEffect(() => {
    // Read business settings for customer auth requirement
    async function loadPortalSettings() {
      try {
        const settings = await customerService.getCustomerSettings(businessId);
        setRegisterWithPassword(settings.register_with_password);
      } catch (err) {
        console.warn('Failed to load customer settings, using default phone-only:', err);
      }
    }
    loadPortalSettings();
  }, [businessId]);

  const loginCustomer = async (phone: string, password?: string): Promise<Customer> => {
    const cleanPhone = phone.trim();
    const customerId = `cust_${cleanPhone}`;
    const docRef = doc(db, 'businesses', businessId, 'customers', customerId);
    const snap = await getDoc(docRef);

    let customerData: Customer;

    if (snap.exists()) {
      customerData = { id: snap.id, ...snap.data() } as Customer;
    } else {
      customerData = {
        id: customerId,
        name: `Guest (${cleanPhone.slice(-4)})`,
        phone: cleanPhone,
        total_orders: 0,
        created_at: serverTimestamp(),
      };
      await setDoc(docRef, customerData, { merge: true });
    }

    const dummyToken = `token_${Date.now()}_${customerId}`;
    localStorage.setItem('smart_ordering_customer', JSON.stringify(customerData));
    localStorage.setItem('smart_ordering_token', dummyToken);

    setCustomer(customerData);
    setToken(dummyToken);
    return customerData;
  };

  const registerCustomer = async (name: string, phone: string, password?: string): Promise<Customer> => {
    const cleanPhone = phone.trim();
    const customerId = `cust_${cleanPhone}`;
    const docRef = doc(db, 'businesses', businessId, 'customers', customerId);

    const customerData: Customer = {
      id: customerId,
      name: name.trim(),
      phone: cleanPhone,
      total_orders: 0,
      created_at: serverTimestamp(),
    };

    await setDoc(docRef, customerData, { merge: true });

    const dummyToken = `token_${Date.now()}_${customerId}`;
    localStorage.setItem('smart_ordering_customer', JSON.stringify(customerData));
    localStorage.setItem('smart_ordering_token', dummyToken);

    setCustomer(customerData);
    setToken(dummyToken);
    return customerData;
  };

  const logoutCustomer = () => {
    localStorage.removeItem('smart_ordering_customer');
    localStorage.removeItem('smart_ordering_token');
    setCustomer(null);
    setToken(null);
  };

  return (
    <CustomerAuthContext.Provider
      value={{
        customer,
        token,
        registerWithPassword,
        loginCustomer,
        registerCustomer,
        logoutCustomer,
        setCustomer,
      }}
    >
      {children}
    </CustomerAuthContext.Provider>
  );
};

export function useCustomerAuth(): CustomerAuthContextType {
  const context = useContext(CustomerAuthContext);
  if (!context) {
    throw new Error('useCustomerAuth must be used within a CustomerAuthProvider');
  }
  return context;
}

export default CustomerAuthContext;
