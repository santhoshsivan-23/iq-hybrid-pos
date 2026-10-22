import React, { createContext, useContext, useState, useEffect, useCallback, useRef } from 'react';
import { Table, Order, OrderItem } from '@/types';
import { tableService } from '@/services/tableService';
import { orderService } from '@/services/orderService';
import { useCustomerAuth } from './CustomerAuthContext';
import { useCart } from './CartContext';
import { DEFAULT_BUSINESS_ID } from '@/config/firebase';
import confetti from 'canvas-confetti';

export type DiningViewMode =
  | 'no_table'
  | 'table_reserved'
  | 'table_available'
  | 'table_occupied'
  | 'current_order'
  | 'menu'
  | 'menu_continue'
  | 'account';

export interface TableSessionContextType {
  tableId: string | null;
  tableInfo: Table | null;
  tableNameDisplay: string;
  activeOrder: Order | null;
  viewMode: DiningViewMode;
  setViewMode: (mode: DiningViewMode) => void;
  isLoadingTable: boolean;
  isSubmittingOrder: boolean;
  orderError: string | null;
  placeOrder: (paymentMethod?: string) => Promise<boolean>;
  refreshTableSession: () => Promise<void>;
}

const TableSessionContext = createContext<TableSessionContextType | undefined>(undefined);

function detectTableIdFromUrl(): string | null {
  if (typeof window === 'undefined') return null;

  // 1. Check Query params: ?tableId=5 or ?tid=5 or ?table=5
  const params = new URLSearchParams(window.location.search);
  const paramId = params.get('tableId') || params.get('table') || params.get('tid');
  if (paramId && paramId.trim()) return paramId.trim();

  // 2. Check Path: /table/:tableId
  const match = window.location.pathname.match(/\/table\/([^/?#]+)/);
  if (match && match[1]) return decodeURIComponent(match[1].trim());

  return null;
}

export const TableSessionProvider: React.FC<{ children: React.ReactNode; businessId?: string }> = ({
  children,
  businessId = DEFAULT_BUSINESS_ID,
}) => {
  const { customer, token } = useCustomerAuth();
  const { cart, cartSubtotal, cartTaxAmt, cartGrandTotal, taxPercentage, clearCart, setShowCartDrawer } = useCart();

  const [tableId] = useState<string | null>(detectTableIdFromUrl);
  const [tableInfo, setTableInfo] = useState<Table | null>(null);
  const [activeOrder, setActiveOrder] = useState<Order | null>(null);
  const [isLoadingTable, setIsLoadingTable] = useState<boolean>(true);
  const [isSubmittingOrder, setIsSubmittingOrder] = useState<boolean>(false);
  const [orderError, setOrderError] = useState<string | null>(null);

  const [viewMode, setViewMode] = useState<DiningViewMode>(() => {
    const id = detectTableIdFromUrl();
    return id ? 'table_available' : 'no_table';
  });

  const orderUnsubRef = useRef<(() => void) | null>(null);

  // 1. Real-time Subscription to Table Document
  useEffect(() => {
    if (!tableId) {
      setTableInfo(null);
      setIsLoadingTable(false);
      setViewMode('no_table');
      return;
    }

    setIsLoadingTable(true);

    const unsubTable = tableService.subscribeToTable(
      tableId,
      (table) => {
        setIsLoadingTable(false);
        if (table) {
          setTableInfo(table);
        } else {
          // Fallback mock representation if document not in Firestore yet
          setTableInfo({
            id: tableId,
            table_number: String(tableId),
            floor_name: 'Dining Area',
            status: 'Available',
          } as Table);
        }
      },
      businessId
    );

    return () => {
      unsubTable();
    };
  }, [tableId, businessId]);

  // 2. Real-time Subscription to Active Order
  const syncActiveOrder = useCallback(async () => {
    if (!tableId) {
      setActiveOrder(null);
      return;
    }

    try {
      const order = await orderService.getActiveTableOrder(tableId, businessId);
      setActiveOrder(order);

      // Clean up previous order listener
      if (orderUnsubRef.current) {
        orderUnsubRef.current();
        orderUnsubRef.current = null;
      }

      // If active order found, subscribe to its real-time changes
      if (order && order.id) {
        orderUnsubRef.current = orderService.subscribeToOrder(
          order.id,
          (updatedOrder) => {
            if (updatedOrder && updatedOrder.order_status !== 'Cancelled') {
              setActiveOrder(updatedOrder);
            } else {
              setActiveOrder(null);
            }
          },
          businessId
        );
      }
    } catch (err) {
      console.warn('Error syncing active table order:', err);
    }
  }, [tableId, businessId]);

  useEffect(() => {
    syncActiveOrder();
    return () => {
      if (orderUnsubRef.current) {
        orderUnsubRef.current();
        orderUnsubRef.current = null;
      }
    };
  }, [syncActiveOrder]);

  // 3. Automated Dining View State Synchronization
  useEffect(() => {
    if (!tableId) {
      setViewMode('no_table');
      return;
    }

    if (activeOrder) {
      // Table has an active order
      const storedCustomer = localStorage.getItem('smart_ordering_customer');
      if (storedCustomer || customer) {
        setViewMode((current) =>
          current === 'menu_continue' || current === 'account' ? current : 'current_order'
        );
      } else {
        setViewMode('table_occupied');
      }
    } else {
      // Table has no active order
      if (tableInfo?.status === 'Reserved') {
        setViewMode('table_reserved');
      } else {
        setViewMode((current) =>
          current === 'menu' || current === 'account' ? current : 'table_available'
        );
      }
    }
  }, [tableId, activeOrder, tableInfo?.status, customer]);

  // 4. Place or Append Order
  const placeOrder = async (paymentMethod = 'Cash'): Promise<boolean> => {
    if (!tableId) {
      setOrderError('No table selected. Please scan your table QR code.');
      return false;
    }

    if (cart.length === 0) {
      setOrderError('Cart is empty.');
      return false;
    }

    setIsSubmittingOrder(true);
    setOrderError(null);

    try {
      const formattedItems: OrderItem[] = cart.map((item) => {
        let displayName = item.product_name;
        if (item.modifiers && item.modifiers.length > 0) {
          displayName += ` (${item.modifiers.map((m) => m.name).join(', ')})`;
        } else if (item.product_type?.toLowerCase() === 'combo' && item.combo_items && item.combo_items.length > 0) {
          displayName += ` [Combo: ${item.combo_items.map((ci) => ci.name).join(', ')}]`;
        }

        return {
          product_id: item.product_id,
          product_name: displayName,
          quantity: item.quantity,
          price: item.unitPrice,
          total: item.total,
          selected_modifiers: item.modifiers?.map((m) => ({
            group_id: m.group_id || 'default',
            group_name: m.group_name || 'Add-on',
            option_id: m.id,
            option_name: m.name,
            price: m.price,
          })),
        };
      });

      let updatedOrNewOrder: Order;

      if (activeOrder && activeOrder.id) {
        // APPEND to existing active order as a new kitchen batch
        updatedOrNewOrder = await orderService.appendItemsToTableOrder(
          activeOrder.id,
          formattedItems,
          taxPercentage,
          businessId
        );
      } else {
        // CREATE new active dining order and atomically mark table as Occupied
        const tableNum = tableInfo?.table_number || String(tableId);
        updatedOrNewOrder = await orderService.createTableOrder(
          tableId,
          tableNum,
          formattedItems,
          {
            name: customer?.name || 'Guest',
            phone: customer?.phone || '',
            customerId: customer?.id,
          },
          taxPercentage,
          businessId
        );
      }

      // Celebrate order submission
      try {
        confetti({
          particleCount: 80,
          spread: 70,
          origin: { y: 0.6 },
        });
      } catch (e) {
        // Confetti fallback
      }

      setActiveOrder(updatedOrNewOrder);
      clearCart();
      setShowCartDrawer(false);
      setViewMode('current_order');
      return true;
    } catch (err: any) {
      console.error('Order placement error:', err);
      setOrderError(err.message || 'Failed to place order. Please check network connection.');
      return false;
    } finally {
      setIsSubmittingOrder(false);
    }
  };

  const tableNameDisplay = tableInfo?.table_number
    ? `Table ${tableInfo.table_number}`
    : tableId
    ? `Table ${tableId}`
    : 'Table —';

  return (
    <TableSessionContext.Provider
      value={{
        tableId,
        tableInfo,
        tableNameDisplay,
        activeOrder,
        viewMode,
        setViewMode,
        isLoadingTable,
        isSubmittingOrder,
        orderError,
        placeOrder,
        refreshTableSession: syncActiveOrder,
      }}
    >
      {children}
    </TableSessionContext.Provider>
  );
};

export function useTableSession(): TableSessionContextType {
  const context = useContext(TableSessionContext);
  if (!context) {
    throw new Error('useTableSession must be used within a TableSessionProvider');
  }
  return context;
}

export default TableSessionContext;
