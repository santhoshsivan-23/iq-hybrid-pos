import {
  collection,
  doc,
  getDocs,
  getDoc,
  addDoc,
  updateDoc,
  deleteDoc,
  query,
  where,
  orderBy,
  serverTimestamp,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { Category, CategoryStatus } from '@/types';

export const categoryService = {
  /**
   * Fetch all categories
   */
  async getCategories(statusOnly?: CategoryStatus, businessId = DEFAULT_BUSINESS_ID): Promise<Category[]> {
    const colRef = collection(db, 'businesses', businessId, 'categories');
    
    try {
      const snap = await getDocs(colRef);
      let list = snap.docs.map((d) => {
        const data = d.data();
        return {
          id: d.id,
          ...data,
          name: data.name || '',
          description: data.description || '',
          status: (data.status || 'Active') as CategoryStatus,
          sort_order: Number(data.sort_order ?? 0),
          image_url: data.image_url || '',
        } as Category;
      });

      if (statusOnly) {
        list = list.filter((c) => c.status === statusOnly);
      }

      list.sort((a, b) => {
        const orderA = a.sort_order ?? 0;
        const orderB = b.sort_order ?? 0;
        if (orderA !== orderB) {
          return orderA - orderB;
        }
        return (a.name || '').localeCompare(b.name || '');
      });

      return list;
    } catch (err) {
      console.error('Error fetching categories from Firestore:', err);
      return [];
    }
  },

  /**
   * Get single category by ID
   */
  async getCategoryById(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<Category | null> {
    const docRef = doc(db, 'businesses', businessId, 'categories', id);
    const snap = await getDoc(docRef);
    if (!snap.exists()) return null;
    return { id: snap.id, ...snap.data() } as Category;
  },

  /**
   * Add new category
   */
  async addCategory(data: Partial<Category>, businessId = DEFAULT_BUSINESS_ID): Promise<Category> {
    const colRef = collection(db, 'businesses', businessId, 'categories');
    const payload = {
      name: data.name || '',
      description: data.description || '',
      image_url: data.image_url || '',
      sort_order: Number(data.sort_order || 0),
      status: data.status || 'Active',
      business_id: businessId,
      products_count: 0,
      created_at: serverTimestamp(),
      updated_at: serverTimestamp(),
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    };
    const ref = await addDoc(colRef, payload);
    return { id: ref.id, ...payload } as Category;
  },

  /**
   * Update existing category
   */
  async updateCategory(id: string, data: Partial<Category>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'categories', id);
    await updateDoc(docRef, {
      ...data,
      updated_at: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  },

  /**
   * Delete category
   */
  async deleteCategory(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'categories', id);
    await deleteDoc(docRef);
  },
};

export default categoryService;
