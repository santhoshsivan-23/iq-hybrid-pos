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
  onSnapshot,
  serverTimestamp,
  Unsubscribe,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { Table, Floor, TableStatus } from '@/types';

export const tableService = {
  /**
   * Fetch all dining floors
   */
  async getFloors(businessId = DEFAULT_BUSINESS_ID): Promise<Floor[]> {
    const colRef = collection(db, 'businesses', businessId, 'floors');
    const q = query(colRef, orderBy('display_order', 'asc'));
    const snap = await getDocs(q);
    return snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as Floor));
  },

  /**
   * Add a dining floor
   */
  async addFloor(name: string, level = 1, businessId = DEFAULT_BUSINESS_ID): Promise<Floor> {
    const colRef = collection(db, 'businesses', businessId, 'floors');
    const payload = {
      name,
      level,
      display_order: level,
      created_at: serverTimestamp(),
    };
    const ref = await addDoc(colRef, payload);
    return { id: ref.id, ...payload };
  },

  /**
   * Fetch all tables, optionally filtered by floor
   */
  async getTables(floorId?: string, businessId = DEFAULT_BUSINESS_ID): Promise<Table[]> {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    
    let q = query(colRef, orderBy('table_number', 'asc'));
    if (floorId && floorId !== 'all') {
      q = query(colRef, where('floor_id', '==', floorId), orderBy('table_number', 'asc'));
    }

    const snap = await getDocs(q);
    return snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as Table));
  },

  /**
   * Get table by ID
   */
  async getTableById(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<Table | null> {
    const docRef = doc(db, 'businesses', businessId, 'tables', id);
    const snap = await getDoc(docRef);
    if (!snap.exists()) return null;
    return { id: snap.id, ...snap.data() } as Table;
  },

  /**
   * Real-time listener for a single table (used by customer ordering)
   */
  subscribeToTable(
    tableId: string,
    onUpdate: (table: Table | null) => void,
    businessId = DEFAULT_BUSINESS_ID
  ): Unsubscribe {
    const docRef = doc(db, 'businesses', businessId, 'tables', tableId);
    return onSnapshot(
      docRef,
      (snap) => {
        if (!snap.exists()) {
          onUpdate(null);
        } else {
          onUpdate({ id: snap.id, ...snap.data() } as Table);
        }
      },
      (err) => {
        console.error(`subscribeToTable error on table ${tableId}:`, err);
        onUpdate(null);
      }
    );
  },

  /**
   * Real-time listener for all dining tables (for Admin live dining layout)
   */
  subscribeToTables(
    onUpdate: (tables: Table[]) => void,
    floorId?: string,
    businessId = DEFAULT_BUSINESS_ID
  ): Unsubscribe {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    let q = query(colRef, orderBy('table_number', 'asc'));
    if (floorId && floorId !== 'all') {
      q = query(colRef, where('floor_id', '==', floorId), orderBy('table_number', 'asc'));
    }

    return onSnapshot(
      q,
      (snap) => {
        const list = snap.docs.map((d) => ({
          id: d.id,
          ...d.data(),
        })) as Table[];
        onUpdate(list);
      },
      (err) => {
        console.error('subscribeToTables error:', err);
      }
    );
  },

  /**
   * Add a new table
   */
  async addTable(data: Partial<Table>, businessId = DEFAULT_BUSINESS_ID): Promise<Table> {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    const tableNum = String(data.table_number || '').trim();
    
    const payload = {
      table_number: tableNum,
      floor_id: data.floor_id || 'main',
      floor_name: data.floor_name || 'Main Hall',
      seating_capacity: Number(data.seating_capacity || 4),
      status: (data.status || 'Available') as TableStatus,
      active_order_id: null,
      created_at: serverTimestamp(),
      updated_at: serverTimestamp(),
    };

    const ref = await addDoc(colRef, payload);
    return { id: ref.id, ...payload };
  },

  /**
   * Update table details
   */
  async updateTable(id: string, data: Partial<Table>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'tables', id);
    await updateDoc(docRef, {
      ...data,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Update table status ('Available' | 'Occupied' | 'Reserved')
   */
  async updateTableStatus(id: string, status: TableStatus, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'tables', id);
    const updates: any = {
      status,
      updated_at: serverTimestamp(),
    };
    if (status === 'Available') {
      updates.active_order_id = null;
    }
    await updateDoc(docRef, updates);
  },

  /**
   * Delete table
   */
  async deleteTable(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'tables', id);
    await deleteDoc(docRef);
  },

  /**
   * Helper to construct smart ordering URL for QR codes
   */
  getTableOrderingUrl(tableId: string, businessId = DEFAULT_BUSINESS_ID): string {
    const origin = typeof window !== 'undefined' ? window.location.origin : 'http://localhost:5173';
    return `${origin}/table/${tableId}?businessId=${businessId}`;
  },
};

export default tableService;
