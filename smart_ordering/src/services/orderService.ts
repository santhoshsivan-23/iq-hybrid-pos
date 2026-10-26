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
  onSnapshot,
  serverTimestamp,
  runTransaction,
  Unsubscribe,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { Order, OrderItem, OrderStatus } from '@/types';

export const orderService = {
  /**
   * Fetch active dining order for a table
   */
  async getActiveTableOrder(tableId: string, businessId = DEFAULT_BUSINESS_ID): Promise<Order | null> {
    const colRef = collection(db, 'businesses', businessId, 'orders');
    // Fetch orders for this table where status is active
    const q = query(
      colRef,
      where('table_id', '==', String(tableId)),
      where('order_status', 'in', ['Placed', 'Processing', 'KitchenIn']),
      orderBy('created_at', 'desc'),
      firestoreLimit(1)
    );

    const snap = await getDocs(q);
    if (snap.empty) return null;
    return { id: snap.docs[0].id, ...snap.docs[0].data() } as Order;
  },

  /**
   * Real-time subscription to an order (Live customer order timeline & Admin orders)
   */
  subscribeToOrder(
    orderId: string,
    onUpdate: (order: Order | null) => void,
    businessId = DEFAULT_BUSINESS_ID
  ): Unsubscribe {
    const docRef = doc(db, 'businesses', businessId, 'orders', orderId);
    return onSnapshot(
      docRef,
      (snap) => {
        if (!snap.exists()) {
          onUpdate(null);
        } else {
          onUpdate({ id: snap.id, ...snap.data() } as Order);
        }
      },
      (err) => {
        console.error(`subscribeToOrder error on order ${orderId}:`, err);
        onUpdate(null);
      }
    );
  },

  /**
   * Real-time subscription to recent orders (Admin dashboard live feed & notifications)
   */
  subscribeToRecentOrders(
    onUpdate: (orders: Order[]) => void,
    limitCount = 20,
    businessId = DEFAULT_BUSINESS_ID
  ): Unsubscribe {
    const colRef = collection(db, 'businesses', businessId, 'orders');
    const q = query(colRef, orderBy('created_at', 'desc'), firestoreLimit(limitCount));

    return onSnapshot(
      q,
      (snap) => {
        const list = snap.docs.map((d) => ({
          id: d.id,
          ...d.data(),
        })) as Order[];
        onUpdate(list);
      },
      (err) => {
        console.error('subscribeToRecentOrders error:', err);
      }
    );
  },

  /**
   * Place a new order on a table
   */
  async createTableOrder(
    tableId: string,
    tableNumber: string,
    items: OrderItem[],
    customerInfo: { name?: string; phone?: string; customerId?: string } = {},
    taxPercentage = 5.0,
    businessId = DEFAULT_BUSINESS_ID
  ): Promise<Order> {
    const ordersCol = collection(db, 'businesses', businessId, 'orders');
    const tableDocRef = doc(db, 'businesses', businessId, 'tables', String(tableId));
    const counterDocRef = doc(db, 'businesses', businessId, 'counters', 'orders');

    return await runTransaction(db, async (transaction) => {
      // 1. Get next sequential order number
      const counterSnap = await transaction.get(counterDocRef);
      let nextNum = 1001;
      if (counterSnap.exists() && counterSnap.data().current) {
        nextNum = counterSnap.data().current + 1;
      }
      transaction.set(counterDocRef, { current: nextNum }, { merge: true });

      // 2. Calculate totals
      const subtotal = items.reduce((sum, item) => sum + (Number(item.total || item.price * item.quantity)), 0);
      const taxAmount = (subtotal * taxPercentage) / 100;
      const grandTotal = subtotal + taxAmount;

      const newOrderDocRef = doc(ordersCol);
      const newOrderData: any = {
        order_number: String(nextNum),
        order_type: 'DineIn',
        terminal_name: 'Smart Ordering',
        terminal_type: 'SmartOrdering',
        table_id: String(tableId),
        table_number: String(tableNumber),
        customer_id: customerInfo.customerId || null,
        customer_name: customerInfo.name || 'Guest',
        customer_phone: customerInfo.phone || '',
        items: items.map(item => ({ ...item, batch_id: 1 })),
        subtotal: Number(subtotal.toFixed(2)),
        tax_percentage: taxPercentage,
        tax_amount: Number(taxAmount.toFixed(2)),
        grand_total: Number(grandTotal.toFixed(2)),
        order_status: 'Placed',
        payment_status: 'Pending',
        created_at: serverTimestamp(),
        updated_at: serverTimestamp(),
      };

      transaction.set(newOrderDocRef, newOrderData);

      // 3. Mark Table as Occupied and assign active order
      transaction.update(tableDocRef, {
        status: 'Occupied',
        has_active_order: true,
        active_order_id: newOrderDocRef.id,
        active_order_number: String(nextNum),
        updated_at: serverTimestamp(),
      });

      // 4. Create initial kitchen ticket so KDS and ODS display the order in real time
      try {
        const ticketDocRef = doc(db, 'businesses', businessId, 'kitchen_tickets', String(nextNum));
        transaction.set(ticketDocRef, {
          ticket_id: nextNum,
          order_id: nextNum,
          order_number: String(nextNum),
          order_type: 'DineIn',
          table_id: String(tableId),
          table_name: tableNumber ? `Table ${tableNumber}` : `Table ${tableId}`,
          customer_name: customerInfo.name || 'Guest',
          terminal_name: 'Smart Ordering',
          terminal_type: 'SmartOrdering',
          items: items.map(item => ({ ...item, batch_id: 1 })),
          item_count: items.reduce((sum, item) => sum + (item.quantity || 1), 0),
          grand_total: Number(grandTotal.toFixed(2)),
          kitchen_ticket_status: 'KitchenIn',
          created_at: serverTimestamp(),
          updated_at: serverTimestamp(),
        });
      } catch (ticketErr) {
        console.warn('Could not create initial kitchen ticket for smart ordering:', ticketErr);
      }

      return {
        id: newOrderDocRef.id,
        ...newOrderData,
      } as Order;
    });
  },

  /**
   * Append new items to an active table order (creating an incremental kitchen batch)
   */
  async appendItemsToTableOrder(
    orderId: string,
    newItems: OrderItem[],
    taxPercentage = 5.0,
    businessId = DEFAULT_BUSINESS_ID
  ): Promise<Order> {
    const orderDocRef = doc(db, 'businesses', businessId, 'orders', orderId);

    return await runTransaction(db, async (transaction) => {
      const orderSnap = await transaction.get(orderDocRef);
      if (!orderSnap.exists()) {
        throw new Error('Order not found.');
      }

      const existingData = orderSnap.data() as Order;
      const existingItems = existingData.items || [];
      
      // Calculate next batch ID
      const maxBatchId = existingItems.reduce((max, item) => Math.max(max, item.batch_id || 1), 1);
      const nextBatchId = maxBatchId + 1;

      const taggedNewItems = newItems.map(item => ({
        ...item,
        batch_id: nextBatchId,
      }));

      const mergedItems = [...existingItems, ...taggedNewItems];

      const subtotal = mergedItems.reduce((sum, item) => sum + (Number(item.total || item.price * item.quantity)), 0);
      const taxAmount = (subtotal * (existingData.tax_percentage || taxPercentage)) / 100;
      const grandTotal = subtotal + taxAmount;

      const updates = {
        items: mergedItems,
        subtotal: Number(subtotal.toFixed(2)),
        tax_amount: Number(taxAmount.toFixed(2)),
        grand_total: Number(grandTotal.toFixed(2)),
        order_status: 'Processing',
        updated_at: serverTimestamp(),
      };

      transaction.update(orderDocRef, updates);

      // Also ensure table status is maintained as Occupied
      if (existingData.table_id) {
        try {
          const tableDocRef = doc(db, 'businesses', businessId, 'tables', String(existingData.table_id));
          transaction.update(tableDocRef, {
            status: 'Occupied',
            has_active_order: true,
            active_order_id: orderId,
            active_order_number: existingData.order_number,
            updated_at: serverTimestamp(),
          });
        } catch (_) {}
      }

      // Update or reopen the kitchen ticket with all items & status KitchenIn
      try {
        const ticketKey = existingData.order_number || orderId;
        const ticketDocRef = doc(db, 'businesses', businessId, 'kitchen_tickets', String(ticketKey));
        transaction.set(ticketDocRef, {
          ticket_id: parseInt(existingData.order_number || '0') || 1000,
          order_id: parseInt(existingData.order_number || '0') || 1000,
          order_number: existingData.order_number || '',
          order_type: 'DineIn',
          table_id: String(existingData.table_id || ''),
          table_name: existingData.table_number ? `Table ${existingData.table_number}` : '',
          customer_name: existingData.customer_name || 'Guest',
          terminal_name: 'Smart Ordering',
          terminal_type: 'SmartOrdering',
          items: mergedItems,
          item_count: mergedItems.reduce((sum, item) => sum + (item.quantity || 1), 0),
          grand_total: Number(grandTotal.toFixed(2)),
          kitchen_ticket_status: 'KitchenIn',
          updated_at: serverTimestamp(),
        }, { merge: true });
      } catch (ticketErr) {
        console.warn('Could not update kitchen ticket on append:', ticketErr);
      }

      return {
        ...existingData,
        ...updates,
      } as Order;
    });
  },

  /**
   * Fetch orders for Admin management
   */
  async getOrders(limitCount = 50, businessId = DEFAULT_BUSINESS_ID): Promise<Order[]> {
    const colRef = collection(db, 'businesses', businessId, 'orders');
    const q = query(colRef, orderBy('created_at', 'desc'), firestoreLimit(limitCount));
    const snap = await getDocs(q);
    return snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as Order));
  },

  /**
   * Update order status
   */
  async updateOrderStatus(orderId: string, status: OrderStatus, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'orders', orderId);
    await updateDoc(docRef, {
      order_status: status,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Delete cancelled orders
   */
  async deleteCancelledOrders(businessId = DEFAULT_BUSINESS_ID): Promise<number> {
    const colRef = collection(db, 'businesses', businessId, 'orders');
    const q = query(colRef, where('order_status', '==', 'Cancelled'));
    const snap = await getDocs(q);
    
    let count = 0;
    for (const d of snap.docs) {
      await deleteDoc(d.ref);
      count++;
    }
    return count;
  },
};

export default orderService;
