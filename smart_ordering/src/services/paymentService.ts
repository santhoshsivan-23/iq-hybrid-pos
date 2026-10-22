import {
  collection,
  doc,
  getDocs,
  addDoc,
  updateDoc,
  deleteDoc,
  query,
  where,
  orderBy,
  serverTimestamp,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { PaymentMethod } from '@/types';

export const paymentService = {
  /**
   * Fetch payment methods, optionally only enabled ones (for customer checkout)
   */
  async getPaymentMethods(enabledOnly = false, businessId = DEFAULT_BUSINESS_ID): Promise<PaymentMethod[]> {
    const colRef = collection(db, 'businesses', businessId, 'payment_methods');
    
    let q = query(colRef, orderBy('display_order', 'asc'));
    if (enabledOnly) {
      q = query(colRef, where('is_enabled', '==', true), orderBy('display_order', 'asc'));
    }

    const snap = await getDocs(q);
    
    // Seed default methods if none exist yet
    if (snap.empty && !enabledOnly) {
      const defaults = [
        { name: 'Cash', code: 'CASH', is_enabled: true, display_order: 1 },
        { name: 'Credit/Debit Card', code: 'CARD', is_enabled: true, display_order: 2 },
        { name: 'UPI / QR Payment', code: 'UPI', is_enabled: true, display_order: 3 },
      ];
      for (const d of defaults) {
        await addDoc(colRef, { ...d, created_at: serverTimestamp() });
      }
      return this.getPaymentMethods(enabledOnly, businessId);
    }

    return snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as PaymentMethod));
  },

  /**
   * Add new payment method
   */
  async addPaymentMethod(data: Partial<PaymentMethod>, businessId = DEFAULT_BUSINESS_ID): Promise<PaymentMethod> {
    const colRef = collection(db, 'businesses', businessId, 'payment_methods');
    const payload = {
      name: data.name || '',
      code: (data.code || data.name || 'CUSTOM').toUpperCase().replace(/\s+/g, '_'),
      is_enabled: data.is_enabled ?? true,
      display_order: Number(data.display_order || 99),
      created_at: serverTimestamp(),
    };
    const ref = await addDoc(colRef, payload);
    return { id: ref.id, ...payload };
  },

  /**
   * Update payment method
   */
  async updatePaymentMethod(id: string, data: Partial<PaymentMethod>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'payment_methods', id);
    await updateDoc(docRef, {
      ...data,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Toggle enabled/disabled status
   */
  async togglePaymentMethod(id: string, currentEnabled: boolean, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'payment_methods', id);
    await updateDoc(docRef, {
      is_enabled: !currentEnabled,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Delete payment method
   */
  async deletePaymentMethod(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'payment_methods', id);
    await deleteDoc(docRef);
  },
};

export default paymentService;
