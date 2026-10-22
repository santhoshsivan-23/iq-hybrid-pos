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
    
    let q = query(colRef, orderBy('sort_order', 'asc'));
    if (statusOnly) {
      q = query(colRef, where('status', '==', statusOnly), orderBy('sort_order', 'asc'));
    }

    const snap = await getDocs(q);
    return snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as Category));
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
      created_at: serverTimestamp(),
      updated_at: serverTimestamp(),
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
