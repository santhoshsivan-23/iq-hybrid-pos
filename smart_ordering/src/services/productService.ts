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
  limit as firestoreLimit,
  startAfter,
  serverTimestamp,
  writeBatch,
  DocumentSnapshot,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { Product, ProductDraft, BulkProductRow } from '@/types';

export interface ProductsQueryOptions {
  businessId?: string;
  categoryId?: string;
  search?: string;
  page?: number;
  limit?: number;
  lastDoc?: DocumentSnapshot;
}

export interface ProductsResponse {
  products: Product[];
  total: number;
  lastDoc?: DocumentSnapshot;
  hasMore: boolean;
}

export const productService = {
  /**
   * Fetch products with pagination and category filtering
   */
  async getProducts(options: ProductsQueryOptions = {}): Promise<ProductsResponse> {
    const bId = options.businessId || DEFAULT_BUSINESS_ID;
    const colRef = collection(db, 'businesses', bId, 'products');

    const constraints: any[] = [orderBy('name', 'asc')];

    if (options.categoryId && options.categoryId !== 'all') {
      constraints.unshift(where('category_id', '==', options.categoryId));
    }

    if (options.limit) {
      constraints.push(firestoreLimit(options.limit));
    }

    if (options.lastDoc) {
      constraints.push(startAfter(options.lastDoc));
    }

    const q = query(colRef, ...constraints);
    const snap = await getDocs(q);

    let list: Product[] = snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as Product));

    // Client-side search filter if query text provided
    if (options.search && options.search.trim()) {
      const s = options.search.trim().toLowerCase();
      list = list.filter((p) =>
        p.name.toLowerCase().includes(s) ||
        (p.barcode && p.barcode.toLowerCase().includes(s)) ||
        (p.sku && p.sku.toLowerCase().includes(s))
      );
    }

    return {
      products: list,
      total: snap.size,
      lastDoc: snap.docs[snap.docs.length - 1],
      hasMore: snap.docs.length === (options.limit || 20),
    };
  },

  /**
   * Get single product by ID
   */
  async getProductById(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<Product | null> {
    const docRef = doc(db, 'businesses', businessId, 'products', id);
    const snap = await getDoc(docRef);
    if (!snap.exists()) return null;
    return { id: snap.id, ...snap.data() } as Product;
  },

  /**
   * Add a new product
   */
  async addProduct(draft: ProductDraft, businessId = DEFAULT_BUSINESS_ID): Promise<Product> {
    const colRef = collection(db, 'businesses', businessId, 'products');
    const payload = {
      ...draft,
      is_in_stock: draft.is_in_stock ?? true,
      price: Number(draft.price || 0),
      cost_price: Number(draft.cost_price || 0),
      created_at: serverTimestamp(),
      updated_at: serverTimestamp(),
    };
    const ref = await addDoc(colRef, payload);
    return { id: ref.id, ...payload } as Product;
  },

  /**
   * Update an existing product
   */
  async updateProduct(id: string, updates: Partial<Product>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'products', id);
    await updateDoc(docRef, {
      ...updates,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Toggle stock availability status
   */
  async toggleStockStatus(id: string, isInStock: boolean, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'products', id);
    await updateDoc(docRef, {
      is_in_stock: isInStock,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Delete a product
   */
  async deleteProduct(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'products', id);
    await deleteDoc(docRef);
  },

  /**
   * Bulk insert products in batches
   */
  async bulkAddProducts(rows: BulkProductRow[], businessId = DEFAULT_BUSINESS_ID): Promise<{ created: number }> {
    const batch = writeBatch(db);
    const colRef = collection(db, 'businesses', businessId, 'products');

    let count = 0;
    for (const row of rows) {
      if (!row.name || !row.name.trim()) continue;
      const newDocRef = doc(colRef);
      batch.set(newDocRef, {
        name: row.name.trim(),
        category_id: row.category_id || '',
        price: Number(row.price || 0),
        cost_price: Number(row.cost_price || 0),
        barcode: row.barcode || '',
        sku: row.sku || '',
        product_type: row.product_type || 'Normal',
        is_in_stock: row.is_in_stock ?? true,
        created_at: serverTimestamp(),
        updated_at: serverTimestamp(),
      });
      count++;
    }

    if (count > 0) {
      await batch.commit();
    }

    return { created: count };
  },
};

export default productService;
