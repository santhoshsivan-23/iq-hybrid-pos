import React, { useState, useEffect, useRef, useCallback, useMemo } from 'react';
import '@/App.css';

// Context Providers
import { CustomerAuthProvider, useCustomerAuth } from './context/CustomerAuthContext';
import { CartProvider, useCart } from './context/CartContext';
import { TableSessionProvider, useTableSession } from './context/TableSessionContext';
import { useBusiness } from '@/shared/context/BusinessContext';

// Services
import { categoryService } from '@/services/categoryService';
import { productService } from '@/services/productService';
import { paymentService } from '@/services/paymentService';
import { settingsService } from '@/services/settingsService';
import { Category, Product, PaymentMethod, BusinessSettings } from '@/types';
import { DocumentSnapshot } from 'firebase/firestore';

// Components
import Header from './components/Header';
import BottomNav from './components/BottomNav';
import ModifierModal from './components/ModifierModal';
import ComboModal from './components/ComboModal';
import CartDrawer from './components/CartDrawer';
import FloatingCartBar from './components/FloatingCartBar';
import AuthModal from './components/AuthModal';

// Pages / Views
import NoTableScanView from './pages/NoTableScanView';
import TableReservedView from './pages/TableReservedView';
import TableOccupiedView from './pages/TableOccupiedView';
import TableAvailableView from './pages/TableAvailableView';
import MenuOrderingView from './pages/MenuOrderingView';
import CurrentOrderView from './pages/CurrentOrderView';
import AccountView from './pages/AccountView';

const CustomerContent: React.FC = () => {
  const { businessId } = useBusiness();
  const { customer, registerWithPassword, loginCustomer, registerCustomer, logoutCustomer } = useCustomerAuth();

  const {
    cart,
    cartSubtotal,
    cartTaxAmt,
    cartGrandTotal,
    cartItemCount,
    taxPercentage,
    showCartDrawer,
    setShowCartDrawer,
    modifierModalItem,
    setModifierModalItem,
    comboModalItem,
    setComboModalItem,
    addToCart,
    updateCartQty,
    clearCart,
    getProductCartQty,
  } = useCart();

  const {
    tableId,
    tableInfo,
    tableNameDisplay,
    activeOrder,
    viewMode,
    setViewMode,
    isSubmittingOrder,
    orderError,
    placeOrder,
  } = useTableSession();

  // ── 1. Settings & Catalogs ──────────────────────────────
  const [businessProfile, setBusinessProfile] = useState<BusinessSettings | null>(null);
  const [categories, setCategories] = useState<Category[]>([]);
  const [selectedCategory, setSelectedCategory] = useState<string>('all');
  const [paymentMethods, setPaymentMethods] = useState<PaymentMethod[]>([]);
  const [selectedPaymentMethod, setSelectedPaymentMethod] = useState<string>('Cash');

  // ── 2. Products Pagination (20 per batch with cursor) ───
  const [products, setProducts] = useState<Product[]>([]);
  const [hasMore, setHasMore] = useState<boolean>(true);
  const [isLoadingProducts, setIsLoadingProducts] = useState<boolean>(false);
  const [isLoadingMore, setIsLoadingMore] = useState<boolean>(false);
  const lastDocRef = useRef<DocumentSnapshot | undefined>(undefined);
  const observerTargetRef = useRef<HTMLDivElement | null>(null);

  // ── 3. Real-time Search ────────────────────────────────
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [searchResults, setSearchResults] = useState<Product[]>([]);
  const [isSearching, setIsSearching] = useState<boolean>(false);

  // ── 4. Customer Auth Modal State ───────────────────────
  const [showAuthModal, setShowAuthModal] = useState<boolean>(false);
  const [authLoading, setAuthLoading] = useState<boolean>(false);
  const [authError, setAuthError] = useState<string>('');
  const [authSuccess, setAuthSuccess] = useState<string>('');

  // Load business profile, categories and payment methods
  useEffect(() => {
    async function loadCatalogs() {
      try {
        const [cats, pms, prof] = await Promise.all([
          categoryService.getCategories('Active', businessId),
          paymentService.getPaymentMethods(true, businessId),
          settingsService.getBusinessSettings(businessId),
        ]);

        setCategories(cats);
        setPaymentMethods(pms);
        if (pms.length > 0) {
          setSelectedPaymentMethod(pms[0].name);
        }
        setBusinessProfile(prof);
      } catch (err) {
        console.warn('Error loading catalogs:', err);
      }
    }
    loadCatalogs();
  }, [businessId]);

  // Fetch Products with 20-batch Cursor Pagination
  const loadProductsBatch = useCallback(
    async (isInitial = false) => {
      if (isInitial) {
        setIsLoadingProducts(true);
        lastDocRef.current = undefined;
      } else {
        if (!hasMore || isLoadingMore || isLoadingProducts) return;
        setIsLoadingMore(true);
      }

      try {
        const res = await productService.getProducts({
          businessId,
          categoryId: selectedCategory === 'all' ? undefined : selectedCategory,
          limit: 20,
          lastDoc: isInitial ? undefined : lastDocRef.current,
        });

        if (isInitial) {
          setProducts(res.products);
        } else {
          setProducts((prev) => {
            const existingIds = new Set(prev.map((p) => p.id));
            const newItems = res.products.filter((p) => !existingIds.has(p.id));
            return [...prev, ...newItems];
          });
        }

        lastDocRef.current = res.lastDoc;
        setHasMore(res.hasMore);
      } catch (err) {
        console.error('Error fetching products:', err);
        if (isInitial) setProducts([]);
        setHasMore(false);
      } finally {
        setIsLoadingProducts(false);
        setIsLoadingMore(false);
      }
    },
    [businessId, selectedCategory, hasMore, isLoadingMore, isLoadingProducts]
  );

  // Trigger initial product fetch when category changes
  useEffect(() => {
    loadProductsBatch(true);
  }, [selectedCategory, businessId]);

  // Instant Debounced Search Handler
  useEffect(() => {
    if (!searchQuery.trim()) {
      setSearchResults([]);
      setIsSearching(false);
      return;
    }

    const timer = setTimeout(async () => {
      setIsSearching(true);
      try {
        const res = await productService.getProducts({
          businessId,
          search: searchQuery.trim(),
          limit: 30,
        });
        setSearchResults(res.products);
      } catch (err) {
        console.warn('Error searching dishes:', err);
        setSearchResults([]);
      } finally {
        setIsSearching(false);
      }
    }, 250);

    return () => clearTimeout(timer);
  }, [searchQuery, businessId]);

  // Infinite Scroll IntersectionObserver
  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        if (
          entries[0].isIntersecting &&
          hasMore &&
          !isLoadingProducts &&
          !isLoadingMore &&
          !searchQuery.trim()
        ) {
          loadProductsBatch(false);
        }
      },
      { threshold: 0.1 }
    );

    const currentEl = observerTargetRef.current;
    if (currentEl) observer.observe(currentEl);
    return () => {
      if (currentEl) observer.unobserve(currentEl);
    };
  }, [hasMore, isLoadingProducts, isLoadingMore, searchQuery, loadProductsBatch]);

  // Group products by category when "All Items" is active
  const groupedProducts = useMemo(() => {
    if (selectedCategory !== 'all') {
      const cat = categories.find((c) => c.id === selectedCategory);
      return [
        {
          category_id: selectedCategory,
          category_name: cat ? cat.name : 'Selected Category',
          items: products,
        },
      ];
    }

    const map = new Map<string, { category_id: string | null; category_name: string; items: Product[] }>();
    map.set('uncategorized', { category_id: null, category_name: 'General Menu', items: [] });

    categories.forEach((cat) => {
      map.set(cat.id, { category_id: cat.id, category_name: cat.name, items: [] });
    });

    products.forEach((p) => {
      const catId = p.category_id;
      if (catId && map.has(catId)) {
        map.get(catId)!.items.push(p);
      } else {
        map.get('uncategorized')!.items.push(p);
      }
    });

    return Array.from(map.values()).filter((group) => group.items.length > 0);
  }, [selectedCategory, categories, products]);

  // Calculate item counts per category for pills
  const categoryCounts = useMemo(() => {
    const counts: Record<string, number> = { all: products.length };
    categories.forEach((cat) => {
      counts[cat.id] = products.filter((p) => p.category_id === cat.id).length;
    });
    return counts;
  }, [categories, products]);

  // Place Order Handler with Customer Authentication Check
  const handlePlaceOrderSubmit = async () => {
    if (cart.length === 0) return;

    if (!customer) {
      setShowCartDrawer(false);
      setShowAuthModal(true);
      setAuthError('Please sign in or register to place your table order.');
      return;
    }

    await placeOrder(selectedPaymentMethod);
  };

  // Customer Auth Submit Handler
  const handleAuthSubmit = async ({
    isRegister,
    name,
    phone,
    password,
  }: {
    isRegister: boolean;
    name?: string;
    phone: string;
    password?: string;
  }) => {
    setAuthError('');
    setAuthSuccess('');

    if (!phone.trim()) {
      setAuthError('Please enter your phone number.');
      return;
    }

    if (isRegister && (!name || !name.trim())) {
      setAuthError('Please enter your full name.');
      return;
    }

    if (registerWithPassword && (!password || !password.trim())) {
      setAuthError('Please enter your password.');
      return;
    }

    setAuthLoading(true);

    try {
      if (isRegister) {
        await registerCustomer(name || 'Guest', phone, password);
        setAuthSuccess('Registration successful! Welcome.');
      } else {
        await loginCustomer(phone, password);
        setAuthSuccess('Welcome back!');
      }

      setShowAuthModal(false);

      // If user had items in cart and wanted to place order, reopen cart
      if (cart.length > 0) {
        setShowCartDrawer(true);
      }
    } catch (err: any) {
      console.error('Customer auth error:', err);
      setAuthError(err.message || 'Authentication failed. Please verify credentials.');
    } finally {
      setAuthLoading(false);
    }
  };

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

      {/* ── MAIN CONTENT: State-driven Dining Views ── */}
      <main className="main-content">
        {/* State 0: No Table Specified (Base QR Scan instructions) */}
        {viewMode === 'no_table' && <NoTableScanView />}

        {/* State 1: Table is Reserved */}
        {viewMode === 'table_reserved' && !activeOrder && (
          <TableReservedView tableNameDisplay={tableNameDisplay} />
        )}

        {/* State 2: Table Occupied by another guest party */}
        {viewMode === 'table_occupied' && !customer && (
          <TableOccupiedView
            tableNameDisplay={tableNameDisplay}
            onOpenLogin={() => setShowAuthModal(true)}
          />
        )}

        {/* State 3: Table Available for new dining session */}
        {viewMode === 'table_available' && !activeOrder && (
          <TableAvailableView
            tableNameDisplay={tableNameDisplay}
            restaurantName={businessProfile?.store_name}
            onStartNewOrder={() => {
              clearCart();
              setViewMode('menu');
            }}
          />
        )}

        {/* State 4: Menu Browsing & Pagination */}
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
            onAddToCart={(p) => addToCart(p)}
            onUpdateCartQty={updateCartQty}
            onOpenModifierModal={setModifierModalItem}
            onOpenComboModal={setComboModalItem}
            onViewActiveOrder={() => setViewMode('current_order')}
            observerTargetRef={observerTargetRef}
            categoryCounts={categoryCounts}
          />
        )}

        {/* State 5: Active Table Order Progression Timeline */}
        {viewMode === 'current_order' && activeOrder && (
          <CurrentOrderView
            tableNameDisplay={tableNameDisplay}
            activeOrder={activeOrder}
            onContinueOrdering={() => setViewMode('menu_continue')}
          />
        )}

        {/* State 6: Customer Account View */}
        {viewMode === 'account' && (
          <AccountView
            customer={customer}
            tableNameDisplay={tableNameDisplay}
            tableId={tableId}
            onLogout={logoutCustomer}
            onBackToMenu={() => setViewMode(activeOrder ? 'menu_continue' : 'menu')}
          />
        )}
      </main>

      {/* ── STICKY FLOATING CART BAR ── */}
      {tableId && viewMode !== 'no_table' && viewMode !== 'table_reserved' && (
        <FloatingCartBar
          cartItemCount={cartItemCount}
          cartGrandTotal={cartGrandTotal}
          hasActiveOrder={Boolean(activeOrder)}
          onOpenCart={() => setShowCartDrawer(true)}
        />
      )}

      {/* ── FIXED BOTTOM NAVIGATION BAR ── */}
      {tableId && viewMode !== 'no_table' && viewMode !== 'table_reserved' && (
        <BottomNav
          currentView={viewMode}
          cartItemCount={cartItemCount}
          hasActiveOrder={Boolean(activeOrder)}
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

      {/* Modifiers Modal */}
      {modifierModalItem && (
        <ModifierModal
          product={modifierModalItem}
          onClose={() => setModifierModalItem(null)}
          onAddCustomized={(product, mods) => addToCart(product, mods)}
        />
      )}

      {/* Combos Modal */}
      {comboModalItem && (
        <ComboModal
          product={comboModalItem}
          onClose={() => setComboModalItem(null)}
          onAddCombo={(product, mods, combos) => addToCart(product, mods, combos)}
        />
      )}

      {/* Cart Drawer Slide-out */}
      {showCartDrawer && (
        <CartDrawer
          tableNameDisplay={tableNameDisplay}
          activeOrder={activeOrder}
          cart={cart}
          cartSubtotal={cartSubtotal}
          cartTaxAmt={cartTaxAmt}
          cartGrandTotal={cartGrandTotal}
          taxPercentage={taxPercentage}
          paymentMethods={paymentMethods}
          selectedPaymentMethod={selectedPaymentMethod}
          onSelectPaymentMethod={setSelectedPaymentMethod}
          onUpdateCartQty={updateCartQty}
          onPlaceOrder={handlePlaceOrderSubmit}
          isPlacingOrder={isSubmittingOrder}
          orderError={orderError}
          onClose={() => setShowCartDrawer(false)}
        />
      )}

      {/* Customer Auth Modal */}
      {showAuthModal && (
        <AuthModal
          tableNameDisplay={tableNameDisplay}
          registerWithPassword={registerWithPassword}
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
};

export const CustomerApp: React.FC = () => {
  const { businessId } = useBusiness();
  return (
    <CustomerAuthProvider businessId={businessId}>
      <CartProvider businessId={businessId}>
        <TableSessionProvider businessId={businessId}>
          <CustomerContent />
        </TableSessionProvider>
      </CartProvider>
    </CustomerAuthProvider>
  );
};

export default CustomerApp;
