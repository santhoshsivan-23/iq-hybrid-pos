import {
  collection,
  doc,
  getDocs,
  getDoc,
  setDoc,
  deleteDoc,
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
    const snap = await getDocs(colRef);
    const floors = snap.docs.map((d) => {
      const data = d.data();
      const rawId = data.id !== undefined ? data.id : d.id;
      return {
        id: String(rawId),
        doc_id: d.id,
        ...data,
        name: data.name || data.floor_name || data.floorName || `Floor ${d.id}`,
        level: data.level ?? 1,
        display_order: data.display_order ?? data.level ?? 1,
      } as Floor;
    });

    floors.sort(
      (a, b) =>
        (a.display_order ?? 0) - (b.display_order ?? 0) ||
        (a.name || '').localeCompare(b.name || '')
    );
    return floors;
  },

  /**
   * Add a dining floor
   */
  async addFloor(name: string, level = 1, businessId = DEFAULT_BUSINESS_ID): Promise<Floor> {
    const colRef = collection(db, 'businesses', businessId, 'floors');
    const numericId = (Date.now() % 900000) + 100000;
    const docId = String(numericId);
    const trimmedName = name.trim();

    const payload = {
      id: numericId,
      name: trimmedName,
      floor_name: trimmedName,
      level,
      display_order: level,
      table_count: 0,
      created_at: serverTimestamp(),
      updated_at: serverTimestamp(),
    };

    await setDoc(doc(colRef, docId), payload);
    return { ...payload, id: docId } as unknown as Floor;
  },

  /**
   * Fetch all tables, optionally filtered by floor
   */
  async getTables(floorId?: string, businessId = DEFAULT_BUSINESS_ID): Promise<Table[]> {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    const snap = await getDocs(colRef);

    let tables = snap.docs.map((d) => {
      const data = d.data();
      const rawId = data.id !== undefined ? data.id : d.id;
      const tableNum = String(
        data.table_number ||
          data.table_name ||
          data.tableName ||
          data.tableNumber ||
          data.name ||
          `Table ${d.id}`
      ).trim();

      return {
        id: String(rawId),
        doc_id: d.id,
        ...data,
        table_number: tableNum,
        table_name: tableNum,
        floor_id: String(data.floor_id ?? data.floorId ?? data.floor_doc_id ?? ''),
        floor_name: data.floor_name || data.floorName || 'Main Hall',
        seating_capacity: Number(data.seating_capacity || data.seatingCapacity || 4),
        status: (data.status || 'Available') as TableStatus,
      } as Table;
    });

    if (floorId && floorId !== 'all') {
      const target = String(floorId).trim().toLowerCase();
      tables = tables.filter(
        (t) =>
          String(t.floor_id).toLowerCase() === target ||
          (t.floor_name && t.floor_name.toLowerCase() === target)
      );
    }

    tables.sort((a, b) =>
      a.table_number.localeCompare(b.table_number, undefined, { numeric: true })
    );
    return tables;
  },

  /**
   * Get table by ID
   */
  async getTableById(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<Table | null> {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    const directSnap = await getDoc(doc(colRef, id));
    if (directSnap.exists()) {
      const data = directSnap.data();
      const tableNum = String(data.table_number || data.table_name || id).trim();
      return {
        id: directSnap.id,
        doc_id: directSnap.id,
        ...data,
        table_number: tableNum,
        table_name: tableNum,
      } as unknown as Table;
    }

    // Fallback: search all docs if passed ID was numeric or hashed
    const all = await getDocs(colRef);
    for (const d of all.docs) {
      const data = d.data();
      if (String(data.id) === String(id) || d.id === id) {
        const tableNum = String(data.table_number || data.table_name || d.id).trim();
        return {
          id: d.id,
          doc_id: d.id,
          ...data,
          table_number: tableNum,
          table_name: tableNum,
        } as unknown as Table;
      }
    }
    return null;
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
          const data = snap.data();
          const tableNum = String(data.table_number || data.table_name || snap.id).trim();
          onUpdate({
            id: snap.id,
            doc_id: snap.id,
            ...data,
            table_number: tableNum,
            table_name: tableNum,
          } as unknown as Table);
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

    return onSnapshot(
      colRef,
      (snap) => {
        let list = snap.docs.map((d) => {
          const data = d.data();
          const rawId = data.id !== undefined ? data.id : d.id;
          const tableNum = String(
            data.table_number ||
              data.table_name ||
              data.tableName ||
              data.tableNumber ||
              data.name ||
              `Table ${d.id}`
          ).trim();

          return {
            id: String(rawId),
            doc_id: d.id,
            ...data,
            table_number: tableNum,
            table_name: tableNum,
            floor_id: String(data.floor_id ?? data.floorId ?? data.floor_doc_id ?? ''),
            floor_name: data.floor_name || data.floorName || 'Main Hall',
            seating_capacity: Number(data.seating_capacity || data.seatingCapacity || 4),
            status: (data.status || 'Available') as TableStatus,
          } as Table;
        });

        if (floorId && floorId !== 'all') {
          const target = String(floorId).trim().toLowerCase();
          list = list.filter(
            (t) =>
              String(t.floor_id).toLowerCase() === target ||
              (t.floor_name && t.floor_name.toLowerCase() === target)
          );
        }

        list.sort((a, b) =>
          a.table_number.localeCompare(b.table_number, undefined, { numeric: true })
        );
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
    const tableNum = String(data.table_number || data.table_name || '').trim();
    const numericId = typeof data.id === 'number' ? data.id : ((Date.now() % 900000) + 100000);
    const docId = String(numericId);

    const payload = {
      id: numericId,
      table_number: tableNum,
      table_name: tableNum,
      floor_id: data.floor_id || 'main',
      floor_name: data.floor_name || 'Main Hall',
      seating_capacity: Number(data.seating_capacity || 4),
      status: (data.status || 'Available') as TableStatus,
      has_active_order: false,
      active_order_id: null,
      active_order_number: null,
      created_at: serverTimestamp(),
      updated_at: serverTimestamp(),
    };

    await setDoc(doc(colRef, docId), payload);
    return { ...payload, id: docId } as unknown as Table;
  },

  /**
   * Update table details
   */
  async updateTable(id: string, data: Partial<Table>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    const updates: Record<string, any> = {
      ...data,
      updated_at: serverTimestamp(),
    };

    if (data.table_number || data.table_name) {
      const name = String(data.table_number || data.table_name).trim();
      updates.table_number = name;
      updates.table_name = name;
    }

    // Direct doc set with merge
    await setDoc(doc(colRef, id), updates, { merge: true });
  },

  /**
   * Update table status ('Available' | 'Occupied' | 'Reserved')
   */
  async updateTableStatus(id: string, status: TableStatus, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    const updates: any = {
      status,
      updated_at: serverTimestamp(),
    };
    if (status === 'Available') {
      updates.active_order_id = null;
      updates.has_active_order = false;
    }
    await setDoc(doc(colRef, id), updates, { merge: true });
  },

  /**
   * Delete table
   */
  async deleteTable(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const colRef = collection(db, 'businesses', businessId, 'tables');
    await deleteDoc(doc(colRef, id));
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
