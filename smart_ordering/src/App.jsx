import React, { useState, useEffect, useRef, useCallback } from 'react';
import './App.css';

// API Services
import {
  fetchCustomerSettings,
  fetchTaxSettings,
  fetchTableDetails,
  fetchActiveTableOrder,
  fetchCategories,
  fetchPaymentMethods,
  fetchProducts,
  searchProducts,
  submitTableOrder,
  customerRegister,
  customerLogin,
} from './api/api';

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
import FloatingCartBar from './components/FloatingCartBar';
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

export default function App() {
  // ── 1. Table Detection ─────────────────────────────────
  const [tableId, setTableId] = useState(() => {
    const params = new URLSearchParams(window.location.search);
    const paramId = params.get('tableId') || params.get('table') || params.get('tid');
    if (paramId && paramId.trim()) return paramId.trim();

    const match = window.location.pathname.match(/\/table\/(\d+)/);
    if (match && match[1]) return match[1];

    return null;
  });

  const [tableInfo, setTableInfo] = useState(null);

  // ── 2. Settings & Customer Auth ────────────────────────
  const [settings, setSettings] = useState({
    register_with_password: false,
    tax_percentage: 5.0,
    enable_delivery_module: false,   // OFF by default until confirmed from server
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

  // ── 3. Active Order & View State ───────────────────────
  const [activeOrder, setActiveOrder] = useState(null);
  // viewMode: 'no_table' | 'table_reserved' | 'table_available' | 'table_occupied' | 'current_order' | 'menu' | 'menu_continue' | 'account'
  const [viewMode, setViewMode] = useState(() => {
    const params = new URLSearchParams(window.location.search);
    const paramId = params.get('tableId') || params.get('table') || params.get('tid');
    const match = window.location.pathname.match(/\/table\/(\d+)/);
    if (paramId || (match && match[1])) {
      return 'table_available';
    }
    return 'no_table';
  });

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
  const [paymentMethods, setPaymentMethods] = useState([]);
  const [selectedPaymentMethod, setSelectedPaymentMethod] = useState('');
  const [isPlacingOrder, setIsPlacingOrder] = useState(false);
  const [orderError, setOrderError] = useState('');

  const observerTarget = useRef(null);

  // Sync Cart to localStorage
  useEffect(() => {
    localStorage.setItem('smart_ordering_cart', JSON.stringify(cart));
  }, [cart]);

  // ── 6. Initial Data Loaders ────────────────────────────

  // Settings & Tax
  useEffect(() => {
    async function loadSettings() {
      try {
        const data = await fetchCustomerSettings();
        if (data.success) {
          setSettings((prev) => ({
            ...prev,
            register_with_password: !!data.register_with_password,
            smart_ordering_base_url: data.smart_ordering_base_url || '',
            enable_delivery_module: !!data.enable_delivery_module,
          }));
        }

        const taxData = await fetchTaxSettings();
        if (taxData.success && taxData.tax_percentage !== undefined) {
          setSettings((prev) => ({ ...prev, tax_percentage: parseFloat(taxData.tax_percentage) || 5.0 }));
        }
      } catch (err) {
        console.warn('Settings load error:', err);
      }
    }
    loadSettings();
  }, []);

  // Table Information
  useEffect(() => {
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
  }, [tableId]);

  // Active Table Order Check
  const checkActiveOrder = useCallback(async () => {
    if (!tableId) return;
    try {
      const data = await fetchActiveTableOrder(tableId);
      if (data.success && data.has_active_order && data.order) {
        setActiveOrder(data.order);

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
        if (tableInfo && tableInfo.status === 'Reserved') {
          setViewMode('table_reserved');
        } else {
          setViewMode((current) => (current === 'menu' || current === 'account' ? current : 'table_available'));
        }
      }
    } catch (err) {
      console.warn('Active table order check error:', err);
    }
  }, [tableId, tableInfo]);

  useEffect(() => {
    checkActiveOrder();
  }, [checkActiveOrder]);

  // Passive 30 s fallback poll — primary updates arrive via Socket.IO;
  // this catches any edge cases where a push was missed (e.g. mid-reconnect).
  useEffect(() => {
    if (!tableId) return;
    const interval = setInterval(() => {
      checkActiveOrder();
    }, 30000);
    return () => clearInterval(interval);
  }, [tableId, checkActiveOrder]);

  // Real-time Socket.IO — only active when Delivery module is enabled
  useEffect(() => {
    if (!tableId || !settings.enable_delivery_module) {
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
  }, [tableId, settings.enable_delivery_module, checkActiveOrder]);

  // Payment Methods (always synced exclusively from Admin Panel Smart Ordering config)
  const loadPaymentMethods = useCallback(async () => {
    try {
      const pmData = await fetchPaymentMethods();
      if (pmData.success && Array.isArray(pmData.payment_methods)) {
        const methods = pmData.payment_methods;
        setPaymentMethods(methods);
        setSelectedPaymentMethod((prev) => {
          if (methods.length === 0) return '';
          const stillValid = methods.some((m) => m.name === prev);
          return stillValid ? prev : methods[0].name;
        });
      } else {
        setPaymentMethods([]);
        setSelectedPaymentMethod('');
      }
    } catch (err) {
      console.warn('Payment methods load error:', err);
    }
  }, []);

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

  const cartSubtotal = parseFloat(cart.reduce((sum, item) => sum + item.total, 0).toFixed(2));
  const cartTaxAmt = parseFloat(((cartSubtotal * settings.tax_percentage) / 100).toFixed(2));
  const cartGrandTotal = parseFloat((cartSubtotal + cartTaxAmt).toFixed(2));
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
    if (!validPayment) {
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

      const payload = {
        table_id: tableId,
        table_name: tableInfo?.table_name || `Table ${tableId}`,
        floor_id: tableInfo?.floor_id || null,
        floor_name: tableInfo?.floor_name || 'Ground Floor',
        customer_name: customer.name,
        customer_phone: customer.phone,
        payment_method: validPayment.name,
        items: orderItemsPayload,
        subtotal: cartSubtotal,
        tax_percentage: settings.tax_percentage,
        tax_amount: cartTaxAmt,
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

      checkActiveOrder();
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
    setViewMode(tableId ? 'table_available' : 'no_table');
    checkActiveOrder();
  };

  const tableNameDisplay = tableInfo?.table_name || (tableId ? `Table ${tableId}` : 'Table —');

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
        onOpenAccount={() => {
          if (customer) {
            setViewMode('account');
          } else {
            setShowAuthModal(true);
          }
        }}
        onOpenAuth={() => setShowAuthModal(true)}
        onOpenMenu={() => {
          if (tableId) setViewMode(activeOrder ? 'menu_continue' : 'menu');
        }}
      />

      {/* ── MAIN CONTENT ── */}
      <main className="main-content">
        {/* State 0: No Table Specified / Base QR Scan Only Screen */}
        {viewMode === 'no_table' && <NoTableScanView />}

        {/* State 0b: Table is Reserved */}
        {viewMode === 'table_reserved' && !activeOrder && (
          <TableReservedView tableNameDisplay={tableNameDisplay} />
        )}

        {/* State 1: Table Occupied */}
        {viewMode === 'table_occupied' && !customer && (
          <TableOccupiedView
            tableNameDisplay={tableNameDisplay}
            onOpenLogin={() => setShowAuthModal(true)}
          />
        )}

        {/* State 2: Current Order */}
        {viewMode === 'current_order' && activeOrder && (
          <CurrentOrderView
            tableNameDisplay={tableNameDisplay}
            activeOrder={activeOrder}
            onContinueOrdering={() => setViewMode('menu_continue')}
          />
        )}

        {/* State 3: Table Available */}
        {viewMode === 'table_available' && !activeOrder && (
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
            onBackToMenu={() => setViewMode(activeOrder ? 'menu_continue' : 'menu')}
          />
        )}
      </main>

      {/* ── FIXED BOTTOM NAVIGATION (Menu | Cart | Account) ── */}
      {tableId && viewMode !== 'no_table' && viewMode !== 'table_reserved' && (
        <BottomNav
          currentView={viewMode}
          cartItemCount={cartItemCount}
          hasActiveOrder={!!activeOrder}
          onNavigateMenu={() => {
            setShowCartDrawer(false);
            setViewMode(activeOrder ? 'menu_continue' : 'menu');
          }}
          onNavigateCart={() => {
            if (cart.length > 0) {
              setShowCartDrawer(true);
            } else if (activeOrder) {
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
          tableNameDisplay={tableNameDisplay}
          activeOrder={activeOrder}
          cart={cart}
          cartSubtotal={cartSubtotal}
          cartTaxAmt={cartTaxAmt}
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
