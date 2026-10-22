import {
  collection,
  doc,
  getDocs,
  getDoc,
  setDoc,
  deleteDoc,
  query,
  orderBy,
  limit as firestoreLimit,
  serverTimestamp,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { Customer, CustomerSettings } from '@/types';

export const customerService = {
  /**
   * Fetch all registered customers
   */
  async getCustomers(limitCount = 50, businessId = DEFAULT_BUSINESS_ID): Promise<Customer[]> {
    const colRef = collection(db, 'businesses', businessId, 'customers');
    const q = query(colRef, orderBy('created_at', 'desc'), firestoreLimit(limitCount));
    const snap = await getDocs(q);
    return snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as Customer));
  },

  /**
   * Delete customer
   */
  async deleteCustomer(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'customers', id);
    await deleteDoc(docRef);
  },

  /**
   * Get smart ordering customer portal settings
   */
  async getCustomerSettings(businessId = DEFAULT_BUSINESS_ID): Promise<CustomerSettings> {
    const docRef = doc(db, 'businesses', businessId, 'settings', 'customer_portal');
    const snap = await getDoc(docRef);
    if (!snap.exists()) {
      return {
        register_with_password: false,
        enable_delivery_module: false,
        base_url: typeof window !== 'undefined' ? window.location.origin : '',
      };
    }
    return snap.data() as CustomerSettings;
  },

  /**
   * Update smart ordering customer portal settings
   */
  async updateCustomerSettings(settings: Partial<CustomerSettings>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'settings', 'customer_portal');
    await setDoc(docRef, {
      ...settings,
      updated_at: serverTimestamp(),
    }, { merge: true });
  },
};

export default customerService;
