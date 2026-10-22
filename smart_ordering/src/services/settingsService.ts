import { doc, getDoc, setDoc, serverTimestamp } from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { TaxSettings, BusinessSettings } from '@/types';

export const settingsService = {
  /**
   * Get tax settings for a business (default 5.0%)
   */
  async getTaxSettings(businessId = DEFAULT_BUSINESS_ID): Promise<TaxSettings> {
    try {
      const docRef = doc(db, 'businesses', businessId, 'settings', 'tax');
      const snap = await getDoc(docRef);
      if (snap.exists()) {
        const data = snap.data();
        return {
          tax_percentage: Number(data.tax_percentage ?? 5.0),
          tax_label: data.tax_label || 'GST / Tax',
          inclusive: !!data.inclusive,
        };
      }
    } catch (err) {
      console.warn('Failed to load tax settings, using default 5%:', err);
    }
    return { tax_percentage: 5.0, tax_label: 'GST / Tax', inclusive: false };
  },

  /**
   * Update tax settings
   */
  async updateTaxSettings(settings: Partial<TaxSettings>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'settings', 'tax');
    await setDoc(docRef, {
      ...settings,
      updated_at: serverTimestamp(),
    }, { merge: true });
  },

  /**
   * Get business profile settings
   */
  async getBusinessSettings(businessId = DEFAULT_BUSINESS_ID): Promise<BusinessSettings> {
    try {
      const docRef = doc(db, 'businesses', businessId, 'settings', 'business_profile');
      const snap = await getDoc(docRef);
      if (snap.exists()) {
        return snap.data() as BusinessSettings;
      }
    } catch (err) {
      console.warn('Failed to load business profile:', err);
    }
    return {
      business_id: businessId,
      store_name: 'IQ Restaurant',
      currency_symbol: '₹',
    };
  },
};

export default settingsService;
