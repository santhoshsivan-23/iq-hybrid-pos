import React, { useState, useEffect, useRef, useCallback } from 'react';
import './App.css';

// API Services
import {
  fetchCustomerSettings,
  fetchSyncSettings,
  fetchTaxSettings,
  fetchTableDetails,
  fetchActiveTableOrder,
  fetchCategories,
  fetchPaymentMethods,
  fetchProducts,
  searchProducts,
  submitTableOrder,
  submitTakeawayOrder,
  customerRegister,
  customerLogin,
} from './api/api';

// Calculation Utilities (exact parity with POS OrderPricing)
import { calculateCartTotals } from './utils/pricing';

// Socket (Smart Ordering real-time — only active when Delivery module is enabled)
import {
  connectTableSocket,
  disconnectTableSocket,
  onTableSocketReconnect,
  onTableEvent,
  offTableEvent,
} from './api/socket';

// Components
import Header from './components/Header';
import ModifierModal from './components/ModifierModal';
import ComboModal from './components/ComboModal';
import CartDrawer from './components/CartDrawer';
import AuthModal from './components/AuthModal';
import BottomNav from './components/BottomNav';

// Pages / Views
import NoTableScanView from './pages/NoTableScanView';
import TableReservedView from './pages/TableReservedView';
import TableOccupiedView from './pages/TableOccupiedView';
import CurrentOrderView from './pages/CurrentOrderView';
import TableAvailableView from './pages/TableAvailableView';
import MenuOrderingView from './pages/MenuOrderingView';
import AccountView from './pages/AccountView';
import TakeawayOrderSuccessView from './pages/TakeawayOrderSuccessView';
import SignUpView from './pages/SignUpView';
import LoginView from './pages/LoginView';

export default function App() {
  // ── Takeaway Mode Detection (/?takeaway) ───────────────
  const [isTakeaway, setIsTakeaway] = useState(() => {
    if (typeof window === 'undefined') return false;
    const params = new URLSearchParams(window.location.search);
    return params.has('takeaway') || params.get('mode') === 'takeaway';
  });

  // ── 1. Table Detection ─────────────────────────────────
  const [tableId, setTableId] = useState(() => {
    const params = new URLSearchParams(window.location.search);
    if (params.has('takeaway') || params.get('mode') === 'takeaway' || params.has('signup') || params.has('login')) {
      return null;
    }
    const paramId = params.get('tableId') || params.get('table') || params.get('tid');
    if (paramId && paramId.trim()) return paramId.trim();

    const match = window.location.pathname.match(/\/table\/(\d+)/);
    if (match && match[1]) return match[1];

    return null;
  });

  const [tableInfo, setTableInfo] = useState(() => {
    const params = new URLSearchParams(window.location.search);
    if (params.has('takeaway') || params.get('mode') === 'takeaway' || params.has('signup') || params.has('login')) {
      return { id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' };
    }
    return null;
  });

  const tableInfoRef = useRef(tableInfo);
  tableInfoRef.current = tableInfo;

  // Takeaway Completed Order State
  const [completedTakeawayOrder, setCompletedTakeawayOrder] = useState(() => {
    try {
      const saved = sessionStorage.getItem('smart_ordering_takeaway_order');
      return saved ? JSON.parse(saved) : null;
    } catch {
      return null;
    }
  });

  // ── 2. Settings & Customer Auth ────────────────────────
  const [settings, setSettings] = useState(() => {
    let initialTax = 5.0;
    try {
      const saved = localStorage.getItem('smart_ordering_sync_settings');
      if (saved) {
        const parsed = JSON.parse(saved);
        if (parsed.tax_percentage != null && Number.isFinite(parseFloat(parsed.tax_percentage))) {
          initialTax = parseFloat(parsed.tax_percentage);
        }
      }
    } catch {
      // ignore
    }
    return {
      register_with_password: false,
      tax_percentage: initialTax,
      enable_delivery_module: false, // OFF by default until confirmed from server
    };
  });

  // Round-Off configuration (stored from Sync Settings API)
  const [roundOff, setRoundOff] = useState(() => {
    try {
      const saved = localStorage.getItem('smart_ordering_sync_settings');
      if (saved) {
        const parsed = JSON.parse(saved);
        return {
          enabled: parsed.round_off_enabled === true || parsed.round_off_enabled === 'true' || parsed.round_off_enabled === 1,
          type: parsed.round_off_type || 'Round Up',
          value: parseFloat(parsed.round_off_value) || 0.05,
        };
      }
    } catch {
      // ignore
    }
    return { enabled: false, type: 'Round Up', value: 0.05 };
  });

  const [customer, setCustomer] = useState(() => {
    try {
      const stored = localStorage.getItem('smart_ordering_customer');
      return stored ? JSON.parse(stored) : null;
    } catch {
      return null;
    }
  });
  const [token, setToken] = useState(() => localStorage.getItem('smart_ordering_token') || '');
  const [showAuthModal, setShowAuthModal] = useState(false);
  const [authLoading, setAuthLoading] = useState(false);
  const [authError, setAuthError] = useState('');
  const [authSuccess, setAuthSuccess] = useState('');

  // Sign-Up / Login Transition State
  const [authPrefill, setAuthPrefill] = useState({ phone: '', password: '' });
  const [authNotice, setAuthNotice] = useState('');

  // ── 3. Active Order & View State ───────────────────────
  const [activeOrder, setActiveOrder] = useState(null);
  // viewMode: 'signup' | 'login' | 'no_table' | 'table_reserved' | 'table_available' | 'table_occupied' | 'current_order' | 'menu' | 'menu_continue' | 'account' | 'takeaway_success'
  const [viewMode, setViewMode] = useState(() => {
    const params = new URLSearchParams(window.location.search);
    if (params.has('signup')) {
      return 'signup';
    }
    if (params.has('login')) {
      return 'login';
    }
    if (params.has('takeaway') || params.get('mode') === 'takeaway') {
      try {
        const savedOrder = sessionStorage.getItem('smart_ordering_takeaway_order');
        if (savedOrder) return 'takeaway_success';
      } catch {}
      return 'menu';
    }
    const paramId = params.get('tableId') || params.get('table') || params.get('tid');
    const match = window.location.pathname.match(/\/table\/(\d+)/);
    if (paramId || (match && match[1])) {
      return 'table_available';
    }
    return 'no_table';
  });

  const viewModeRef = useRef(viewMode);
  viewModeRef.current = viewMode;
  const isCheckingOrderRef = useRef(false);

  // Browser navigation sync (URL back/forward buttons)
  useEffect(() => {
    const handlePopState = () => {
      const params = new URLSearchParams(window.location.search);
      if (params.has('signup')) {
        setViewMode('signup');
      } else if (params.has('login')) {
        setViewMode('login');
      } else if (params.has('takeaway') || params.get('mode') === 'takeaway') {
        setIsTakeaway(true);
        setTableInfo({ id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' });
        setViewMode('menu');
      } else {
        const paramId = params.get('tableId') || params.get('table') || params.get('tid');
        if (paramId) {
          setIsTakeaway(false);
          setTableId(paramId.trim());
          setViewMode('table_available');
        }
      }
    };
    window.addEventListener('popstate', handlePopState);
    return () => window.removeEventListener('popstate', handlePopState);
  }, []);

  // ── 4. Categories & Products (20 per request) ──────────
  const [categories, setCategories] = useState([]);
  const [selectedCategory, setSelectedCategory] = useState('all');
  const [products, setProducts] = useState([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(true);
  const [isLoadingProducts, setIsLoadingProducts] = useState(false);
  const [isLoadingMore, setIsLoadingMore] = useState(false);

  // Search State
  const [searchQuery, setSearchQuery] = useState('');
  const [searchResults, setSearchResults] = useState([]);
  const [isSearching, setIsSearching] = useState(false);

  // ── 5. Modals & Cart ───────────────────────────────────
  const [modifierModalItem, setModifierModalItem] = useState(null);
  const [comboModalItem, setComboModalItem] = useState(null);
  const [cart, setCart] = useState(() => {
    try {
      const saved = localStorage.getItem('smart_ordering_cart');
      return saved ? JSON.parse(saved) : [];
    } catch {
      return [];
    }
  });
  const [showCartDrawer, setShowCartDrawer] = useState(false);

  // Payment Methods (loaded & stored from Sync Settings)
  const [paymentMethods, setPaymentMethods] = useState(() => {
    try {
      const saved = localStorage.getItem('smart_ordering_sync_settings');
      if (saved) {
        const parsed = JSON.parse(saved);
        if (Array.isArray(parsed.payment_methods) && parsed.payment_methods.length > 0) {
          return parsed.payment_methods;
        }
      }
    } catch {
      // ignore
    }
    return [];
  });

  const [selectedPaymentMethod, setSelectedPaymentMethod] = useState(() => {
    try {
      const saved = localStorage.getItem('smart_ordering_sync_settings');
      if (saved) {
        const parsed = JSON.parse(saved);
        if (Array.isArray(parsed.payment_methods) && parsed.payment_methods.length > 0) {
          const cardMethod = parsed.payment_methods.find(
            (m) => (m.code && m.code.toLowerCase() === 'card') || m.name.toLowerCase().includes('card')
          );
          if (isTakeaway && cardMethod) return cardMethod.name;
          return parsed.payment_methods[0].name;
        }
      }
    } catch {
      // ignore
    }
    return isTakeaway ? 'Card' : '';
  });
  const [isPlacingOrder, setIsPlacingOrder] = useState(false);
  const [orderError, setOrderError] = useState('');

  const observerTarget = useRef(null);

  // Sync Cart to localStorage
  useEffect(() => {
    localStorage.setItem('smart_ordering_cart', JSON.stringify(cart));
  }, [cart]);

  // ── Sync Settings API (Tax, Round Off, Payment Mode) ──
  const syncAppSettings = useCallback(async () => {
    try {
      const syncData = await fetchSyncSettings();
      if (syncData && syncData.success) {
        const taxPct = Number.isFinite(parseFloat(syncData.tax_percentage))
          ? parseFloat(syncData.tax_percentage)
          : (parseFloat(syncData.settings?.tax_percentage) || 5.0);

        const roEnabled = syncData.round_off_enabled !== undefined
          ? (syncData.round_off_enabled === true || syncData.round_off_enabled === 'true' || syncData.round_off_enabled === 1)
          : (syncData.settings?.round_off_enabled === 'true' || syncData.settings?.round_off_enabled === '1');

        const roType = syncData.round_off_type || syncData.settings?.round_off_type || 'Round Up';
        const roVal = parseFloat(syncData.round_off_value || syncData.settings?.round_off_value) || 0.05;

        // Extract and filter payment methods for Smart Ordering
        const rawMethods = Array.isArray(syncData.payment_methods) ? syncData.payment_methods : [];
        const smartOrderingMethods = rawMethods
          .filter((m) => {
            const isEnabled = m.is_enabled === 1 || m.is_enabled === true || m.is_enabled === '1' || m.is_enabled === 'true';
            if (!isEnabled) return false;
            const avail = String(m.available_in || 'both').trim().toLowerCase();
            return avail === 'smart ordering' || avail === 'smart_ordering' || avail === 'both';
          })
          .sort((a, b) => {
            const orderA = parseInt(a.display_order, 10) || 0;
            const orderB = parseInt(b.display_order, 10) || 0;
            if (orderA !== orderB) return orderA - orderB;
            return (parseInt(a.id, 10) || 0) - (parseInt(b.id, 10) || 0);
          });

        const syncBundle = {
          tax_percentage: taxPct,
          round_off_enabled: roEnabled,
          round_off_type: roType,
          round_off_value: roVal,
          payment_methods: smartOrderingMethods,
          synced_at: syncData.synced_at || new Date().toISOString(),
        };

        // Store Tax, Round Off, and Payment Mode in localStorage
        localStorage.setItem('smart_ordering_sync_settings', JSON.stringify(syncBundle));

        // Update React state
        setSettings((prev) => ({
          ...prev,
          tax_percentage: taxPct,
          register_with_password: syncData.settings?.register_with_password === 'true' || syncData.settings?.register_with_password === '1',
          smart_ordering_base_url: syncData.settings?.smart_ordering_base_url || prev.smart_ordering_base_url || '',
        }));

        setRoundOff({
          enabled: roEnabled,
          type: roType,
          value: roVal,
        });

        if (smartOrderingMethods.length > 0) {
          setPaymentMethods(smartOrderingMethods);
          setSelectedPaymentMethod((prev) => {
            const cardMethod = smartOrderingMethods.find(
              (m) => (m.code && m.code.toLowerCase() === 'card') || m.name.toLowerCase().includes('card')
            );
            if (isTakeaway && cardMethod) return cardMethod.name;
            const stillValid = smartOrderingMethods.some((m) => m.name === prev);
            return stillValid ? prev : (cardMethod ? cardMethod.name : smartOrderingMethods[0].name);
          });
        }

        return syncBundle;
      }
    } catch (err) {
      console.warn('Sync settings load error:', err);
    }
    return null;
  }, [isTakeaway]);

  // ── 6. Initial Data Loaders ────────────────────────────

  // Settings & Tax
  useEffect(() => {
    async function loadSettings() {
      try {
        await syncAppSettings();

        const data = await fetchCustomerSettings();
        if (data && data.success) {
          setSettings((prev) => ({
            ...prev,
            register_with_password: !!data.register_with_password,
            smart_ordering_base_url: data.smart_ordering_base_url || prev.smart_ordering_base_url || '',
            enable_delivery_module: !!data.enable_delivery_module,
          }));
        }

        const taxData = await fetchTaxSettings();
        if (taxData && taxData.success && taxData.tax_percentage !== undefined) {
          setSettings((prev) => ({ ...prev, tax_percentage: parseFloat(taxData.tax_percentage) || 5.0 }));
        }
      } catch (err) {
        console.warn('Settings load error:', err);
      }
    }
    loadSettings();
  }, [syncAppSettings]);

  // Table Information
  useEffect(() => {
    if (viewModeRef.current === 'signup' || viewModeRef.current === 'login') {
      return;
    }

    if (isTakeaway) {
      setTableInfo({ id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' });
      return;
    }

    if (!tableId) {
      setTableInfo(null);
      setViewMode('no_table');
      return;
    }

    async function loadTable() {
      try {
        const data = await fetchTableDetails(tableId);
        if (data.success && data.table) {
          setTableInfo(data.table);
          if (data.table.status === 'Reserved') {
            setViewMode('table_reserved');
          }
        } else {
          setTableInfo({ id: tableId, table_name: `Table ${tableId}`, floor_name: 'Dine-In Area' });
        }
      } catch {
        setTableInfo({ id: tableId, table_name: `Table ${tableId}`, floor_name: 'Ground Floor' });
      }
    }
    loadTable();
  }, [tableId, isTakeaway]);

  // Active Table Order Check
  const checkActiveOrder = useCallback(async () => {
    if (isTakeaway || !tableId || viewModeRef.current === 'signup' || viewModeRef.current === 'login') return;
    if (isCheckingOrderRef.current) return;
    isCheckingOrderRef.current = true;
    try {
      const data = await fetchActiveTableOrder(tableId);
      if (data && data.success && data.has_active_order && data.order) {
        setActiveOrder((prev) => {
          if (
            prev &&
            prev.id === data.order.id &&
            prev.order_status === data.order.order_status &&
            prev.payment_status === data.order.payment_status &&
            prev.items?.length === data.order.items?.length
          ) {
            return prev;
          }
          return data.order;
        });

        // If customer signed in, show Current Order; else show Table Occupied
        const storedCustomer = localStorage.getItem('smart_ordering_customer');
        if (storedCustomer) {
          setViewMode((current) => (current === 'menu_continue' || current === 'account' ? current : 'current_order'));
        } else {
          setViewMode('table_occupied');
        }
      } else {
        // Table has no active order
        setActiveOrder(null);
        if (tableInfoRef.current && tableInfoRef.current.status === 'Reserved') {
          setViewMode('table_reserved');
        } else {
          setViewMode((current) => (current === 'menu' || current === 'account' ? current : 'table_available'));
        }
      }
    } catch (err) {
      console.warn('Active table order check error:', err);
    } finally {
      isCheckingOrderRef.current = false;
    }
  }, [tableId, isTakeaway]);

  useEffect(() => {
    checkActiveOrder();
  }, [checkActiveOrder]);

  // Passive 30 s fallback poll — primary updates arrive via Socket.IO;
  // this catches any edge cases where a push was missed (e.g. mid-reconnect).
  useEffect(() => {
    if (isTakeaway || !tableId) return;
    const interval = setInterval(() => {
      checkActiveOrder();
    }, 30000);
    return () => clearInterval(interval);
  }, [tableId, isTakeaway, checkActiveOrder]);

  // Real-time Socket.IO — only active when Delivery module is enabled
  useEffect(() => {
    if (isTakeaway || !tableId || !settings.enable_delivery_module) {
      // Module is OFF: disconnect any leftover socket and skip.
      disconnectTableSocket();
      return;
    }

    // Register snapshot sync on every reconnect (catches missed events).
    onTableSocketReconnect(checkActiveOrder);

    // Listen for real-time table events.
    const handleOrderUpdated = () => checkActiveOrder();
    const handleOrderCompleted = () => checkActiveOrder();
    const handleTableUpdated = (updatedTable) => {
      if (updatedTable && String(updatedTable.id) === String(tableId)) {
        setTableInfo((prev) => ({ ...prev, ...updatedTable }));
        if (updatedTable.status === 'Reserved') {
          setViewMode('table_reserved');
        } else if (updatedTable.status === 'Available') {
          setViewMode((current) => (current === 'table_reserved' ? 'table_available' : current));
        }
      }
    };
    const handleKitchenReady = (data) => {
      checkActiveOrder();
      console.log('Kitchen ready event:', data);
    };

    onTableEvent('table_order.updated', handleOrderUpdated);
    onTableEvent('table_order.completed', handleOrderCompleted);
    onTableEvent('table.updated', handleTableUpdated);
    onTableEvent('kitchen_ticket_ready', handleKitchenReady);

    connectTableSocket(tableId);

    // Snapshot sync when tab/phone screen returns to foreground.
    const handleVisibilityChange = () => {
      if (document.visibilityState === 'visible') {
        checkActiveOrder();
      }
    };
    document.addEventListener('visibilitychange', handleVisibilityChange);

    return () => {
      offTableEvent('table_order.updated', handleOrderUpdated);
      offTableEvent('table_order.completed', handleOrderCompleted);
      offTableEvent('table.updated', handleTableUpdated);
      offTableEvent('kitchen_ticket_ready', handleKitchenReady);
      document.removeEventListener('visibilitychange', handleVisibilityChange);
      disconnectTableSocket();
    };
  }, [tableId, isTakeaway, settings.enable_delivery_module, checkActiveOrder]);

  // Payment Methods (always synced exclusively from Admin Panel Smart Ordering config)
  const loadPaymentMethods = useCallback(async () => {
    try {
      const pmData = await fetchPaymentMethods();
      if (pmData.success && Array.isArray(pmData.payment_methods)) {
        const methods = pmData.payment_methods;
        setPaymentMethods(methods);
        setSelectedPaymentMethod((prev) => {
          if (methods.length === 0) return isTakeaway ? 'Card' : '';
          const cardMethod = methods.find(
            (m) => (m.code && m.code.toLowerCase() === 'card') || m.name.toLowerCase().includes('card')
          );
          if (isTakeaway && cardMethod) return cardMethod.name;
          const stillValid = methods.some((m) => m.name === prev);
          return stillValid ? prev : (cardMethod ? cardMethod.name : methods[0].name);
        });
      } else {
        setPaymentMethods([]);
        setSelectedPaymentMethod(isTakeaway ? 'Card' : '');
      }
    } catch (err) {
      console.warn('Payment methods load error:', err);
    }
  }, [isTakeaway]);

  // Categories & Payment Methods
  useEffect(() => {
    async function loadCatalogs() {
      try {
        const catData = await fetchCategories();
        if (catData.success && Array.isArray(catData.categories)) {
          setCategories(catData.categories);
        }
      } catch (err) {
        console.warn('Catalog load error:', err);
      }
    }
    loadCatalogs();
    loadPaymentMethods();
  }, [loadPaymentMethods]);

  // Refresh enabled payment methods whenever CartDrawer opens
  useEffect(() => {
    if (showCartDrawer) {
      loadPaymentMethods();
    }
  }, [showCartDrawer, loadPaymentMethods]);

  // Products Loader (20 per load)
  const loadProducts = useCallback(async (pageNum = 1, categoryId = 'all', append = false) => {
    try {
      if (pageNum === 1) setIsLoadingProducts(true);
      else setIsLoadingMore(true);

      const data = await fetchProducts({ page: pageNum, limit: 20, categoryId });

      if (data.success && Array.isArray(data.products)) {
        if (append) {
          setProducts((prev) => {
            const existingIds = new Set(prev.map((p) => p.id));
            const newItems = data.products.filter((p) => !existingIds.has(p.id));
            return [...prev, ...newItems];
          });
        } else {
          setProducts(data.products);
        }

        const totalPages = data.pagination ? data.pagination.totalPages : 1;
        setHasMore(pageNum < totalPages);
      } else {
        if (!append) setProducts([]);
        setHasMore(false);
      }
    } catch (err) {
      console.error('Products load error:', err);
    } finally {
      setIsLoadingProducts(false);
      setIsLoadingMore(false);
    }
  }, []);

  useEffect(() => {
    setPage(1);
    setHasMore(true);
    loadProducts(1, selectedCategory, false);
  }, [selectedCategory, loadProducts]);

  // Real-time Product Search Handler
  useEffect(() => {
    if (!searchQuery.trim()) {
      setSearchResults([]);
      setIsSearching(false);
      return;
    }

    const timer = setTimeout(async () => {
      setIsSearching(true);
      try {
        const data = await searchProducts(searchQuery.trim());
        if (data.success && Array.isArray(data.products)) {
          setSearchResults(data.products);
        } else {
          setSearchResults([]);
        }
      } catch (err) {
        console.warn('Search products error:', err);
        setSearchResults([]);
      } finally {
        setIsSearching(false);
      }
    }, 250);

    return () => clearTimeout(timer);
  }, [searchQuery]);

  // Infinite Scroll Observer for 20 products
  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries[0].isIntersecting && hasMore && !isLoadingProducts && !isLoadingMore && !searchQuery.trim()) {
          setPage((prevPage) => {
            const nextPage = prevPage + 1;
            loadProducts(nextPage, selectedCategory, true);
            return nextPage;
          });
        }
      },
      { threshold: 0.1 }
    );

    const currentTarget = observerTarget.current;
    if (currentTarget) observer.observe(currentTarget);
    return () => {
      if (currentTarget) observer.unobserve(currentTarget);
    };
  }, [hasMore, isLoadingProducts, isLoadingMore, selectedCategory, searchQuery, loadProducts]);

  // ── 7. Cart & Order Handlers ───────────────────────────

  const handleAddToCart = (product, modifiers = []) => {
    const isCombo = product.product_type === 'combo';
    const modifierTotal = modifiers.reduce((acc, m) => acc + (parseFloat(m.price) || 0), 0);
    const unitPrice = parseFloat((parseFloat(product.price) + modifierTotal).toFixed(2));
    const modKey = modifiers.map((m) => m.id).sort().join('-');
    const cartKey = `${product.id}_${modKey}_${isCombo ? 'combo' : 'item'}`;

    setCart((prev) => {
      const existingIndex = prev.findIndex((item) => item.cartKey === cartKey);
      if (existingIndex !== -1) {
        const updated = [...prev];
        updated[existingIndex].quantity += 1;
        updated[existingIndex].total = parseFloat((updated[existingIndex].quantity * updated[existingIndex].unitPrice).toFixed(2));
        return updated;
      } else {
        return [
          ...prev,
          {
            cartKey,
            product_id: product.id,
            product_name: product.name,
            product_type: product.product_type || 'normal',
            unitPrice,
            quantity: 1,
            total: unitPrice,
            modifiers,
            combo_items: product.combo_items || [],
          },
        ];
      }
    });
  };

  const handleUpdateCartQty = (cartKey, delta) => {
    setCart((prev) => {
      return prev
        .map((item) => {
          if (item.cartKey === cartKey) {
            const newQty = item.quantity + delta;
            if (newQty <= 0) return null;
            return {
              ...item,
              quantity: newQty,
              total: parseFloat((newQty * item.unitPrice).toFixed(2)),
            };
          }
          return item;
        })
        .filter(Boolean);
    });
  };

  const getProductCartQty = (productId) => {
    return cart
      .filter((item) => item.product_id === productId)
      .reduce((sum, item) => sum + item.quantity, 0);
  };

  const cartTotals = calculateCartTotals(cart, {
    taxPercentage: settings.tax_percentage,
    roundOff,
  });
  const cartSubtotal = cartTotals.subtotal;
  const cartTaxAmt = cartTotals.taxAmount;
  const cartOriginalAmt = cartTotals.originalAmount;
  const cartRoundOffAmt = cartTotals.roundOffAmount;
  const cartRoundOffType = cartTotals.roundOffType;
  const hasRoundOff = cartTotals.hasRoundOff;
  const cartPayableAmt = cartTotals.payableAmount;
  const cartGrandTotal = cartTotals.payableAmount;
  const cartItemCount = cart.reduce((sum, item) => sum + item.quantity, 0);

  const handlePlaceOrder = async () => {
    if (cart.length === 0) return;
    if (!customer) {
      setShowCartDrawer(false);
      setShowAuthModal(true);
      setAuthError('Please sign in or register to place your order.');
      return;
    }

    const validPayment = paymentMethods.find((m) => m.name === selectedPaymentMethod);
    if (!validPayment && !isTakeaway) {
      setOrderError(
        paymentMethods.length === 0
          ? 'No payment methods are currently available for Smart Ordering. Please contact restaurant staff.'
          : 'Please select a valid payment method before placing your order.'
      );
      return;
    }

    setIsPlacingOrder(true);
    setOrderError('');

    try {
      const orderItemsPayload = cart.map((item) => {
        let displayName = item.product_name;
        if (item.modifiers && item.modifiers.length > 0) {
          displayName += ` (${item.modifiers.map((m) => m.name).join(', ')})`;
        } else if (item.product_type === 'combo' && item.combo_items && item.combo_items.length > 0) {
          displayName += ` [Combo: ${item.combo_items.map((ci) => ci.name).join(', ')}]`;
        }

        return {
          product_id: item.product_id,
          product_name: displayName,
          quantity: item.quantity,
          price: item.unitPrice,
          total: item.total,
        };
      });

      // ── Takeaway Flow: POS Quick Sale Completion ──
      if (isTakeaway) {
        const chosenPayment = validPayment ? validPayment.name : (selectedPaymentMethod || 'Card');
        const takeawayPayload = {
          channel: 'Smart Ordering',
          customer_id: customer?.id || null,
          customer_name: customer?.name || null,
          customer_phone: customer?.phone || null,
          payment_method: chosenPayment,
          items: orderItemsPayload,
          subtotal: cartSubtotal,
          tax_percentage: settings.tax_percentage,
          tax_amount: cartTaxAmt,
          original_amount: cartOriginalAmt,
          round_off_amount: cartRoundOffAmt,
          round_off_type: cartRoundOffType,
          payable_amount: cartPayableAmt,
          grand_total: cartGrandTotal,
          order_type: 'QuickSale',
          order_status: 'Completed',
          payment_status: 'Paid',
        };

        const data = await submitTakeawayOrder(takeawayPayload, token);

        if (data.success && data.order) {
          setCart([]);
          setShowCartDrawer(false);
          setCompletedTakeawayOrder(data.order);
          try {
            sessionStorage.setItem('smart_ordering_takeaway_order', JSON.stringify(data.order));
          } catch {}
          setViewMode('takeaway_success');
        } else {
          setOrderError(data.message || 'Failed to place takeaway order.');
        }
        return;
      }

      // ── Dine-In Table Flow: Kitchen In ──
      const payload = {
        table_id: tableId,
        table_name: tableInfo?.table_name || `Table ${tableId}`,
        floor_id: tableInfo?.floor_id || null,
        floor_name: tableInfo?.floor_name || 'Ground Floor',
        customer_id: customer?.id || null,
        customer_name: customer?.name || null,
        customer_phone: customer?.phone || null,
        payment_method: validPayment.name,
        items: orderItemsPayload,
        subtotal: cartSubtotal,
        tax_percentage: settings.tax_percentage,
        tax_amount: cartTaxAmt,
        original_amount: cartOriginalAmt,
        round_off_amount: cartRoundOffAmt,
        round_off_type: cartRoundOffType,
        payable_amount: cartPayableAmt,
        grand_total: cartGrandTotal,
        order_type: 'DineIn',
        order_status: 'KitchenIn',
      };

      const data = await submitTableOrder(tableId, payload, token);

      if (data.success && data.order) {
        setCart([]);
        setShowCartDrawer(false);
        setActiveOrder(data.order);
        setViewMode('current_order');
      } else {
        setOrderError(data.message || 'Failed to place order.');
      }
    } catch (err) {
      console.error('Order placement error:', err);
      setOrderError('Network error connecting to restaurant server.');
    } finally {
      setIsPlacingOrder(false);
    }
  };

  // ── 8. Auth & Profile Handlers ─────────────────────────

  const handleAuthSubmit = async ({ isRegister, name, phone, password }) => {
    setAuthError('');
    setAuthSuccess('');

    if (!phone.trim()) {
      setAuthError('Please enter your phone number.');
      return;
    }
    if (isRegister && !name.trim()) {
      setAuthError('Please enter your full name.');
      return;
    }
    if (settings.register_with_password && !password.trim()) {
      setAuthError('Please enter your password.');
      return;
    }

    setAuthLoading(true);

    try {
      const payload = {
        phone: phone.trim(),
        password: password ? password.trim() : undefined,
        name: name ? name.trim() : undefined,
      };

      const data = isRegister ? await customerRegister(payload) : await customerLogin(payload);

      if (!data.success) {
        setAuthError(data.message || 'Authentication failed.');
        setAuthLoading(false);
        return;
      }

      setCustomer(data.customer);
      setToken(data.token);
      localStorage.setItem('smart_ordering_customer', JSON.stringify(data.customer));
      localStorage.setItem('smart_ordering_token', data.token);
      setShowAuthModal(false);

      // Call sync settings API after login/register to store latest Tax, Round Off and Payment Mode
      await syncAppSettings();

      if (!isTakeaway) {
        checkActiveOrder();
      }
    } catch (err) {
      console.error('Auth error:', err);
      setAuthError('Network error. Please try again.');
    } finally {
      setAuthLoading(false);
    }
  };

  const handleLogout = () => {
    setCustomer(null);
    setToken('');
    localStorage.removeItem('smart_ordering_customer');
    localStorage.removeItem('smart_ordering_token');
    if (isTakeaway) {
      setViewMode('menu');
    } else {
      setViewMode(tableId ? 'table_available' : 'no_table');
      checkActiveOrder();
    }
  };

  // ── 8b. Sign-Up & Login Page Handlers (/?signup & /?login) ──
  const handleRegisterSuccess = ({ phone, password }) => {
    setAuthPrefill({ phone, password });
    setAuthNotice('Registration successful! Please log in with your newly created credentials.');
    setViewMode('login');
    try {
      window.history.pushState(null, '', '/?login');
    } catch {}
  };

  const handleGoToLogin = () => {
    setViewMode('login');
    setAuthNotice('');
    try {
      window.history.pushState(null, '', '/?login');
    } catch {}
  };

  const handleGoToSignUp = () => {
    setViewMode('signup');
    setAuthNotice('');
    try {
      window.history.pushState(null, '', '/?signup');
    } catch {}
  };

  const handleLoginSuccess = async (loggedInCustomer, authToken) => {
    setCustomer(loggedInCustomer);
    setToken(authToken);
    try {
      localStorage.setItem('smart_ordering_customer', JSON.stringify(loggedInCustomer));
      localStorage.setItem('smart_ordering_token', authToken);
    } catch {}

    // Fetch and store latest Tax, Round Off and Payment Mode
    await syncAppSettings();

    // Automatically redirect the user to the Takeaway screen
    setIsTakeaway(true);
    setTableInfo({ id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' });
    setViewMode('menu');
    setAuthNotice('');
    try {
      window.history.pushState(null, '', '/?takeaway');
    } catch {}
  };

  const tableNameDisplay = (viewMode === 'signup' || viewMode === 'login' || isTakeaway)
    ? 'Takeaway'
    : (tableInfo?.table_name || (tableId ? `Table ${tableId}` : 'Table —'));

  // Group products by category when "All" is selected
  const groupedProducts = (() => {
    if (selectedCategory !== 'all') {
      return [{ category_id: selectedCategory, category_name: 'Selected Category', items: products }];
    }

    const map = new Map();
    map.set('uncategorized', { category_id: null, category_name: 'General Menu', items: [] });

    categories.forEach((cat) => {
      map.set(cat.id, { category_id: cat.id, category_name: cat.name, items: [] });
    });

    products.forEach((p) => {
      const catId = p.category_id;
      if (catId && map.has(catId)) {
        map.get(catId).items.push(p);
      } else {
        map.get('uncategorized').items.push(p);
      }
    });

    return Array.from(map.values()).filter((group) => group.items.length > 0);
  })();

  return (
    <div className="app-container">
      {/* ── HEADER ── */}
      <Header
        tableId={tableId}
        tableNameDisplay={tableNameDisplay}
        customer={customer}
        isTakeaway={isTakeaway || viewMode === 'signup' || viewMode === 'login'}
        onOpenAccount={() => {
          if (customer) {
            setViewMode('account');
          } else {
            setShowAuthModal(true);
          }
        }}
        onOpenAuth={() => setShowAuthModal(true)}
        onOpenMenu={() => {
          if (tableId || isTakeaway) {
            setViewMode(isTakeaway ? 'menu' : (activeOrder ? 'menu_continue' : 'menu'));
          } else if (viewMode === 'signup' || viewMode === 'login') {
            setIsTakeaway(true);
            setViewMode('menu');
            try {
              window.history.pushState(null, '', '/?takeaway');
            } catch {}
          }
        }}
      />

      {/* ── MAIN CONTENT ── */}
      <main className="main-content">
        {/* State: Sign-Up Page (/?signup) */}
        {viewMode === 'signup' && (
          <SignUpView
            onRegisterSuccess={handleRegisterSuccess}
            onGoToLogin={handleGoToLogin}
          />
        )}

        {/* State: Login Page (/?login) */}
        {viewMode === 'login' && (
          <LoginView
            initialPhone={authPrefill.phone}
            initialPassword={authPrefill.password}
            registrationNotice={authNotice}
            onLoginSuccess={handleLoginSuccess}
            onGoToSignUp={handleGoToSignUp}
          />
        )}

        {/* State 0: No Table Specified / Base QR Scan Only Screen */}
        {viewMode === 'no_table' && !isTakeaway && <NoTableScanView />}

        {/* State 0b: Table is Reserved */}
        {viewMode === 'table_reserved' && !isTakeaway && !activeOrder && (
          <TableReservedView tableNameDisplay={tableNameDisplay} />
        )}

        {/* State 1: Table Occupied */}
        {viewMode === 'table_occupied' && !isTakeaway && !customer && (
          <TableOccupiedView
            tableNameDisplay={tableNameDisplay}
            onOpenLogin={() => setShowAuthModal(true)}
          />
        )}

        {/* State 2: Current Order */}
        {viewMode === 'current_order' && !isTakeaway && activeOrder && (
          <CurrentOrderView
            tableNameDisplay={tableNameDisplay}
            activeOrder={activeOrder}
            onContinueOrdering={() => setViewMode('menu_continue')}
          />
        )}

        {/* State 3: Table Available */}
        {viewMode === 'table_available' && !isTakeaway && !activeOrder && (
          <TableAvailableView
            tableNameDisplay={tableNameDisplay}
            onStartNewOrder={() => {
              setCart([]);
              setViewMode('menu');
            }}
          />
        )}

        {/* State 4: Product Menu (20 per load & Search) */}
        {(viewMode === 'menu' || viewMode === 'menu_continue') && (
          <MenuOrderingView
            activeOrder={activeOrder}
            categories={categories}
            selectedCategory={selectedCategory}
            onSelectCategory={setSelectedCategory}
            groupedProducts={groupedProducts}
            isLoadingProducts={isLoadingProducts}
            isLoadingMore={isLoadingMore}
            hasMore={hasMore}
            searchQuery={searchQuery}
            onSearchChange={setSearchQuery}
            searchResults={searchResults}
            isSearching={isSearching}
            getProductCartQty={getProductCartQty}
            onAddToCart={handleAddToCart}
            onUpdateCartQty={handleUpdateCartQty}
            onOpenModifierModal={setModifierModalItem}
            onOpenComboModal={setComboModalItem}
            onViewActiveOrder={() => setViewMode('current_order')}
            observerTargetRef={observerTarget}
          />
        )}

        {/* State 5: Customer Account & Sign Out View */}
        {viewMode === 'account' && (
          <AccountView
            customer={customer}
            tableNameDisplay={tableNameDisplay}
            tableId={tableId}
            onLogout={handleLogout}
            onBackToMenu={() => setViewMode(isTakeaway ? 'menu' : (activeOrder ? 'menu_continue' : 'menu'))}
          />
        )}

        {/* State 6: Takeaway Order Completed Success View */}
        {viewMode === 'takeaway_success' && completedTakeawayOrder && (
          <TakeawayOrderSuccessView
            order={completedTakeawayOrder}
            onStartNewOrder={() => {
              setCompletedTakeawayOrder(null);
              try {
                sessionStorage.removeItem('smart_ordering_takeaway_order');
              } catch {}
              setCart([]);
              setViewMode('menu');
            }}
          />
        )}
      </main>

      {/* ── FIXED BOTTOM NAVIGATION (Menu | Cart | Account) ── */}
      {(tableId || isTakeaway) &&
        viewMode !== 'no_table' &&
        viewMode !== 'table_reserved' &&
        viewMode !== 'signup' &&
        viewMode !== 'login' && (
        <BottomNav
          currentView={viewMode}
          cartItemCount={cartItemCount}
          hasActiveOrder={!isTakeaway && !!activeOrder}
          onNavigateMenu={() => {
            setShowCartDrawer(false);
            setViewMode(isTakeaway ? 'menu' : (activeOrder ? 'menu_continue' : 'menu'));
          }}
          onNavigateCart={() => {
            if (cart.length > 0) {
              setShowCartDrawer(true);
            } else if (!isTakeaway && activeOrder) {
              setShowCartDrawer(false);
              setViewMode('current_order');
            } else {
              setShowCartDrawer(true);
            }
          }}
          onNavigateAccount={() => {
            setShowCartDrawer(false);
            if (customer) {
              setViewMode('account');
            } else {
              setShowAuthModal(true);
            }
          }}
        />
      )}

      {/* ── MODALS ── */}
      {modifierModalItem && (
        <ModifierModal
          product={modifierModalItem}
          onClose={() => setModifierModalItem(null)}
          onAddCustomized={handleAddToCart}
        />
      )}

      {comboModalItem && (
        <ComboModal
          product={comboModalItem}
          onClose={() => setComboModalItem(null)}
          onAddCombo={handleAddToCart}
        />
      )}

      {showCartDrawer && (
        <CartDrawer
          isTakeaway={isTakeaway}
          tableNameDisplay={tableNameDisplay}
          activeOrder={activeOrder}
          cart={cart}
          cartSubtotal={cartSubtotal}
          cartTaxAmt={cartTaxAmt}
          cartOriginalAmt={cartOriginalAmt}
          cartRoundOffAmt={cartRoundOffAmt}
          cartRoundOffType={cartRoundOffType}
          hasRoundOff={hasRoundOff}
          cartPayableAmt={cartPayableAmt}
          cartGrandTotal={cartGrandTotal}
          taxPercentage={settings.tax_percentage}
          paymentMethods={paymentMethods}
          selectedPaymentMethod={selectedPaymentMethod}
          onSelectPaymentMethod={setSelectedPaymentMethod}
          onUpdateCartQty={handleUpdateCartQty}
          onPlaceOrder={handlePlaceOrder}
          isPlacingOrder={isPlacingOrder}
          orderError={orderError}
          onClose={() => setShowCartDrawer(false)}
        />
      )}

      {showAuthModal && (
        <AuthModal
          tableNameDisplay={tableNameDisplay}
          registerWithPassword={settings.register_with_password}
          onAuthSubmit={handleAuthSubmit}
          authLoading={authLoading}
          authError={authError}
          authSuccess={authSuccess}
          initialTab="login"
          onClose={() => setShowAuthModal(false)}
        />
      )}
    </div>
  );
}
