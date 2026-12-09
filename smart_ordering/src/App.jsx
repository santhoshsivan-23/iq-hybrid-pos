import React, { useState, useEffect, useRef, useCallback } from 'react';
import './App.css';
import { resetPageScroll } from './utils/scroll';

// API Services
import {
  fetchCustomerSettings,
  fetchSyncSettings,
  fetchCartConfig,
  fetchTaxSettings,
  fetchTableDetails,
  validateDynamicQr,
  fetchActiveTableOrder,
  fetchCategories,
  fetchPaymentMethods,
  fetchProducts,
  searchProducts,
  submitTableOrder,
  submitTakeawayOrder,
  customerRegister,
  customerLogin,
  fetchDisplayAssets,
  resolveImageUrl,
  getStoredBusinessId,
  getStoredLocationId,
  getUrlBusinessId,
  getUrlLocationId,
  setStoredLocationId,
  syncUrlBranchContext,
} from './api/api';

// Calculation Utilities (exact parity with POS OrderPricing)
import { calculateCartTotals, round2 } from './utils/pricing';
import { buildCartSignature, buildOrderItemPayload } from './utils/modifierSelection';

// Socket (Smart Ordering real-time — only active when Delivery module is enabled)
import {
  connectTableSocket,
  disconnectTableSocket,
  onTableSocketReconnect,
  offTableSocketReconnect,
  onTableEvent,
  offTableEvent,
  isAuthorizedTableEvent,
} from './api/socket';

// Components
import Header from './components/Header';
import ModifierModal from './components/ModifierModal';
import ComboModal from './components/ComboModal';
import AuthModal from './components/AuthModal';
import BottomNav from './components/BottomNav';

// Pages / Views
import LandingView from './pages/LandingView';
import NoTableScanView from './pages/NoTableScanView';
import TableReservedView from './pages/TableReservedView';
import TableOccupiedView from './pages/TableOccupiedView';
import CurrentOrderView from './pages/CurrentOrderView';
import MenuOrderingView from './pages/MenuOrderingView';
import QrExpiredView from './pages/QrExpiredView';
import AccountView from './pages/AccountView';
import TakeawayOrderSuccessView from './pages/TakeawayOrderSuccessView';
import SignUpView from './pages/SignUpView';
import LoginView from './pages/LoginView';
import CartView from './pages/CartView';
import OrdersView from './pages/OrdersView';
import AdminPortalApp from './admin/AdminPortalApp';
import SuperAdminApp from './superadmin/SuperAdminApp';
import { isSuperAdminPath } from './superadmin/superAdminRoutes';

function getScopedStorageSuffix(businessId, locationId) {
  const bizPart = businessId ? String(businessId).trim() : 'default';
  const locPart = locationId ? String(locationId).trim() : 'default';
  return `${bizPart}_${locPart}`;
}

function readScopedJson(storage, key, fallback = null) {
  try {
    if (!storage) return fallback;
    const raw = storage.getItem(key);
    return raw ? JSON.parse(raw) : fallback;
  } catch {
    return fallback;
  }
}

function parseSyncSettingsToState(parsed) {
  const taxPct = parsed?.tax_percentage != null && Number.isFinite(parseFloat(parsed.tax_percentage))
    ? parseFloat(parsed.tax_percentage)
    : 5.0;
  const ro = {
    enabled: parsed?.round_off_enabled === true || parsed?.round_off_enabled === 'true' || parsed?.round_off_enabled === 1,
    type: parsed?.round_off_type || 'Round Up',
    value: parseFloat(parsed?.round_off_value) || 0.05,
  };
  return {
    taxPct,
    ro,
    activeTaxGroup: parsed?.active_tax_group || null,
    paymentMethods: Array.isArray(parsed?.payment_methods) ? parsed.payment_methods : [],
  };
}

function SmartOrderingApp() {
  // Sync URL business_id / location_id into sessionStorage BEFORE any initializer reads sessionStorage
  useState(() => {
    syncUrlBranchContext();
    return null;
  });

  // ── Takeaway Mode Detection (/?takeaway or path-based /menu, /cart) ──
  const [isTakeaway, setIsTakeaway] = useState(() => {
    if (typeof window === 'undefined') return false;
    const params = new URLSearchParams(window.location.search);
    if (params.has('takeaway') || params.get('mode') === 'takeaway') {
      try {
        sessionStorage.setItem('smart_ordering_is_takeaway', 'true');
        sessionStorage.removeItem('smart_ordering_table_id');
      } catch { }
      return true;
    }
    const pathname = window.location.pathname.toLowerCase();
    const paramId = params.get('tableId') || params.get('table') || params.get('tid');
    const hasTableInUrl = Boolean(paramId && paramId.trim()) || /\/table\/(\d+)/.test(pathname);
    try {
      const saved = sessionStorage.getItem('smart_ordering_is_takeaway');
      if (!hasTableInUrl && saved === 'true') return true;
    } catch { }

    if (!paramId && (pathname === '/menu' || pathname === '/cart')) {
      try {
        const savedTable = sessionStorage.getItem('smart_ordering_table_id');
        if (!savedTable) {
          sessionStorage.setItem('smart_ordering_is_takeaway', 'true');
          return true;
        }
      } catch { }
    }
    return false;
  });

  // ── 1. Table Detection ─────────────────────────────────
  const [tableId, setTableId] = useState(() => {
    if (typeof window === 'undefined') return null;
    const params = new URLSearchParams(window.location.search);
    if (params.has('takeaway') || params.get('mode') === 'takeaway') {
      try { sessionStorage.removeItem('smart_ordering_table_id'); } catch { }
      return null;
    }
    const paramId = params.get('tableId') || params.get('table') || params.get('tid');
    if (paramId && paramId.trim()) {
      try {
        sessionStorage.setItem('smart_ordering_table_id', paramId.trim());
        sessionStorage.removeItem('smart_ordering_is_takeaway');
      } catch { }
      return paramId.trim();
    }

    const match = window.location.pathname.match(/\/table\/(\d+)/);
    if (match && match[1]) {
      try {
        sessionStorage.setItem('smart_ordering_table_id', match[1]);
        sessionStorage.removeItem('smart_ordering_is_takeaway');
      } catch { }
      return match[1];
    }

    try {
      const saved = sessionStorage.getItem('smart_ordering_table_id');
      if (saved && saved.trim()) return saved.trim();
    } catch { }

    return null;
  });

  // ── 1a. Dynamic QR Token Detection (kept strictly separate from Static QR) ──
  const [qrToken] = useState(() => {
    if (typeof window === 'undefined') return null;
    const params = new URLSearchParams(window.location.search);
    if (params.has('takeaway') || params.get('mode') === 'takeaway') {
      try { sessionStorage.removeItem('smart_ordering_qr_token'); } catch { }
      return null;
    }
    const tokenParam = params.get('token') || params.get('qr_token') || params.get('qrToken');
    if (tokenParam && tokenParam.trim()) {
      try { sessionStorage.setItem('smart_ordering_qr_token', tokenParam.trim()); } catch { }
      return tokenParam.trim();
    }
    // Scanning a Static QR URL (with tableId and no token) clears any stale session token
    const hasTableInUrl =
      Boolean(params.get('tableId') || params.get('table') || params.get('tid')) ||
      /\/table\/(\d+)/.test(window.location.pathname);
    if (hasTableInUrl) {
      try { sessionStorage.removeItem('smart_ordering_qr_token'); } catch { }
      return null;
    }
    try {
      const savedToken = sessionStorage.getItem('smart_ordering_qr_token');
      if (savedToken && savedToken.trim()) return savedToken.trim();
    } catch { }
    return null;
  });

  const [isValidatingQr, setIsValidatingQr] = useState(() => Boolean(qrToken && !isTakeaway));
  const [qrExpired, setQrExpired] = useState(false);
  const [qrExpiredMessage, setQrExpiredMessage] = useState('QR Code Expired. Please Scan a New QR Code.');
  const qrExpiredRef = useRef(qrExpired);
  qrExpiredRef.current = qrExpired;

  // Static QR (?tableId=... without Dynamic QR token) uses the exact same payment flow as Takeaway.
  // Dynamic QR (?tableId=...&token=...) continues using the Dine-In Pay After Dining flow.
  const isStaticQr = !isTakeaway && Boolean(tableId) && !qrToken;
  const usesTakeawayPayment = isTakeaway || isStaticQr;

  // ── 1b. Business ID & Location ID Detection (URL-first) ───────────────
  const [businessId, setBusinessId] = useState(() => {
    if (typeof window === 'undefined') return null;
    return getStoredBusinessId();
  });

  const [locationId, setLocationId] = useState(() => {
    if (typeof window === 'undefined') return null;
    const urlLoc = getUrlLocationId();
    if (urlLoc) {
      setStoredLocationId(urlLoc);
      return urlLoc;
    }
    const params = new URLSearchParams(window.location.search);
    const hasTableInUrl = Boolean(params.get('tableId') || params.get('table') || params.get('tid'))
      || /\/table\/(\d+)/.test(window.location.pathname);
    const isFreshRootBizEntry = Boolean(getUrlBusinessId())
      && !hasTableInUrl
      && window.location.pathname === '/'
      && !params.has('cart')
      && !params.has('orders')
      && !params.has('account')
      && !params.has('menu');
    if (isFreshRootBizEntry) {
      try { sessionStorage.removeItem('smart_ordering_location_id'); } catch { }
      return null;
    }
    return getStoredLocationId();
  });

  const scopedSuffix = getScopedStorageSuffix(businessId, locationId);

  const [tableInfo, setTableInfo] = useState(() => {
    if (typeof window === 'undefined') return null;
    const params = new URLSearchParams(window.location.search);
    if (params.has('takeaway') || params.get('mode') === 'takeaway') {
      return { id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' };
    }
    try {
      const savedTakeaway = sessionStorage.getItem('smart_ordering_is_takeaway');
      if (savedTakeaway === 'true') {
        return { id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' };
      }
    } catch { }
    return null;
  });

  const tableInfoRef = useRef(tableInfo);
  tableInfoRef.current = tableInfo;

  // Takeaway Completed Order State (scoped per business + location)
  const [completedTakeawayOrder, setCompletedTakeawayOrder] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    return readScopedJson(
      typeof sessionStorage !== 'undefined' ? sessionStorage : null,
      `smart_ordering_takeaway_order_${initialSuffix}`,
      null
    );
  });

  // ── 2. Settings & Customer Auth ────────────────────────
  const [settings, setSettings] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    const parsed = readScopedJson(
      typeof localStorage !== 'undefined' ? localStorage : null,
      `smart_ordering_sync_settings_${initialSuffix}`,
      null
    );
    const { taxPct } = parseSyncSettingsToState(parsed);
    return {
      register_with_password: false,
      tax_percentage: taxPct,
      enable_delivery_module: false, // OFF by default until confirmed from server
    };
  });

  // Round-Off configuration (stored per business + location from Sync Settings API)
  const [roundOff, setRoundOff] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    const parsed = readScopedJson(
      typeof localStorage !== 'undefined' ? localStorage : null,
      `smart_ordering_sync_settings_${initialSuffix}`,
      null
    );
    return parseSyncSettingsToState(parsed).ro;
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

  // ── Smart Ordering Asset Management & Headline Config (scoped per business + location) ──
  const [displayAssets, setDisplayAssets] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    return readScopedJson(
      typeof sessionStorage !== 'undefined' ? sessionStorage : null,
      `smart_ordering_display_assets_${initialSuffix}`,
      null
    );
  });

  useEffect(() => {
    let isMounted = true;
    const cacheKey = `smart_ordering_display_assets_${scopedSuffix}`;
    const cached = readScopedJson(typeof sessionStorage !== 'undefined' ? sessionStorage : null, cacheKey, null);
    setDisplayAssets(cached);

    fetchDisplayAssets(businessId, locationId)
      .then((res) => {
        if (!isMounted) return;
        if (res && res.success) {
          setDisplayAssets(res);
          try {
            sessionStorage.setItem(cacheKey, JSON.stringify(res));
          } catch { }
        }
      })
      .catch((err) => console.warn('Could not fetch display assets:', err));

    return () => {
      isMounted = false;
    };
  }, [businessId, locationId, scopedSuffix]);

  const landingImageUrl = resolveImageUrl(displayAssets?.landing_image?.image_url) || '';
  const logoUrl = resolveImageUrl(displayAssets?.logo?.image_url) || '';
  const headlineConfig = displayAssets?.config || null;

  // viewMode: 'landing' | 'signup' | 'login' | 'no_table' | 'table_reserved' | 'table_available' | 'table_occupied' | 'current_order' | 'menu' | 'menu_continue' | 'account' | 'takeaway_success'
  const getInitialViewMode = () => {
    if (typeof window === 'undefined') return 'landing';
    const pathname = window.location.pathname.toLowerCase();
    const params = new URLSearchParams(window.location.search);

    // 1. Direct path routing: Landing (/ or /landing), Menu (/menu), Cart (/cart), Account (/account)
    if (pathname === '/menu') {
      return 'menu';
    }
    if (pathname === '/cart') {
      return 'cart';
    }
    if (pathname === '/account') {
      return 'account';
    }
    if (pathname === '/orders' || pathname === '/order_history') {
      return 'orders';
    }
    if (pathname === '/login') {
      return 'login';
    }
    if (pathname === '/signup') {
      return 'signup';
    }
    if (pathname === '/order') {
      return 'current_order';
    }
    if (pathname === '/order_success' || pathname === '/takeaway_success') {
      return 'takeaway_success';
    }
    if (pathname === '/' || pathname === '/landing') {
      return 'landing';
    }

    // 2. Query param backwards compatibility
    if (params.has('signup')) return 'signup';
    if (params.has('login')) return 'login';
    if (params.has('cart')) return 'cart';
    if (params.has('account')) return 'account';
    if (params.has('orders')) return 'orders';
    if (params.has('takeaway') || params.get('mode') === 'takeaway') {
      const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
      const savedOrder = readScopedJson(
        typeof sessionStorage !== 'undefined' ? sessionStorage : null,
        `smart_ordering_takeaway_order_${initialSuffix}`,
        null
      );
      if (savedOrder) return 'takeaway_success';
      return 'landing';
    }

    // Default to landing
    return 'landing';
  };

  const [viewMode, setViewMode] = useState(getInitialViewMode);
  const viewModeRef = useRef(viewMode);
  viewModeRef.current = viewMode;
  const isCheckingOrderRef = useRef(false);

  // ── Unified Path-Based Navigation Helper ────────────────
  const navigateTo = useCallback((target, options = {}) => {
    if (qrExpiredRef.current) {
      setViewMode('qr_expired');
      return;
    }

    let cleanPath = target;
    let targetView = 'menu';

    if (cleanPath === '/' || cleanPath === '/landing' || cleanPath === 'landing') {
      cleanPath = '/';
      targetView = 'landing';
    } else if (cleanPath === '/menu' || cleanPath === 'menu') {
      cleanPath = '/menu';
      targetView = (!usesTakeawayPayment && activeOrder) ? 'menu_continue' : 'menu';
    } else if (cleanPath === '/cart' || cleanPath === 'cart') {
      cleanPath = '/cart';
      targetView = 'cart';
    } else if (cleanPath === '/account' || cleanPath === 'account') {
      cleanPath = '/account';
      targetView = 'account';
    } else if (cleanPath === '/orders' || cleanPath === 'orders' || cleanPath === '/order_history') {
      cleanPath = '/orders';
      targetView = 'orders';
    } else if (cleanPath === '/login' || cleanPath === 'login') {
      cleanPath = '/login';
      targetView = 'login';
    } else if (cleanPath === '/signup' || cleanPath === 'signup') {
      cleanPath = '/signup';
      targetView = 'signup';
    } else if (cleanPath === '/order' || cleanPath === 'current_order') {
      cleanPath = '/order';
      targetView = 'current_order';
    } else if (cleanPath === '/order_success' || cleanPath === 'takeaway_success') {
      cleanPath = '/order_success';
      targetView = 'takeaway_success';
    } else {
      targetView = cleanPath;
      if (targetView === 'menu' || targetView === 'menu_continue') {
        cleanPath = '/menu';
      } else if (targetView === 'cart') {
        cleanPath = '/cart';
      } else if (targetView === 'account') {
        cleanPath = '/account';
      } else if (targetView === 'orders') {
        cleanPath = '/orders';
      } else if (targetView === 'login') {
        cleanPath = '/login';
      } else if (targetView === 'signup') {
        cleanPath = '/signup';
      } else if (targetView === 'landing' || targetView === 'table_available') {
        cleanPath = '/';
      }
    }

    setViewMode(targetView);

    // Enforce independent page navigation: always reset scroll position to top
    resetPageScroll();

    try {
      if (typeof window !== 'undefined') {
        const nextParams = new URLSearchParams();
        const activeBiz = businessId || getStoredBusinessId();
        const activeLoc = locationId || getStoredLocationId();
        if (activeBiz) nextParams.set('business_id', String(activeBiz).trim());
        if (activeLoc) nextParams.set('location_id', String(activeLoc).trim());
        const nextSearch = nextParams.toString() ? `?${nextParams.toString()}` : '';
        const targetUrl = `${cleanPath}${nextSearch}`;

        if (options.replace) {
          window.history.replaceState(null, '', targetUrl);
        } else if (window.location.pathname !== cleanPath || window.location.search !== nextSearch) {
          window.history.pushState(null, '', targetUrl);
        }
      }
    } catch { }
  }, [usesTakeawayPayment, activeOrder, businessId, locationId]);

  // Scroll to top immediately on any route / viewMode transition
  useEffect(() => {
    resetPageScroll();
  }, [viewMode]);

  // Browser navigation sync (URL back/forward buttons)
  useEffect(() => {
    const handlePopState = () => {
      resetPageScroll();
      const urlBiz = getUrlBusinessId();
      const urlLoc = getUrlLocationId();
      if (urlBiz && urlBiz !== businessId) {
        setBusinessId(urlBiz);
      }
      if (urlLoc && urlLoc !== locationId) {
        setStoredLocationId(urlLoc);
        setLocationId(urlLoc);
      }
      if (qrExpiredRef.current) {
        setViewMode('qr_expired');
        return;
      }
      const pathname = window.location.pathname.toLowerCase();
      const params = new URLSearchParams(window.location.search);

      if (pathname === '/menu') {
        setViewMode((!usesTakeawayPayment && activeOrder) ? 'menu_continue' : 'menu');
      } else if (pathname === '/cart') {
        setViewMode('cart');
      } else if (pathname === '/account') {
        setViewMode('account');
      } else if (pathname === '/orders' || pathname === '/order_history') {
        setViewMode('orders');
      } else if (pathname === '/login') {
        setViewMode('login');
      } else if (pathname === '/signup') {
        setViewMode('signup');
      } else if (pathname === '/' || pathname === '/landing') {
        setViewMode('landing');
      } else if (pathname === '/order') {
        setViewMode('current_order');
      } else if (pathname === '/order_success' || pathname === '/takeaway_success') {
        setViewMode('takeaway_success');
      } else if (params.has('signup')) {
        setViewMode('signup');
      } else if (params.has('login')) {
        setViewMode('login');
      } else if (params.has('cart')) {
        setViewMode('cart');
      } else if (params.has('account')) {
        setViewMode('account');
      } else if (params.has('orders')) {
        setViewMode('orders');
      } else {
        setViewMode('landing');
      }
    };
    window.addEventListener('popstate', handlePopState);
    return () => window.removeEventListener('popstate', handlePopState);
  }, [usesTakeawayPayment, activeOrder, businessId, locationId]);

  // ── 4. Categories & Products (20 per request) ──────────
  const [categories, setCategories] = useState([]);
  const [selectedCategory, setSelectedCategory] = useState('all');
  const [products, setProducts] = useState([]);
  const [page, setPage] = useState(1);
  const [hasMore, setHasMore] = useState(true);
  const [isLoadingProducts, setIsLoadingProducts] = useState(true);
  const [isLoadingMore, setIsLoadingMore] = useState(false);
  const [menuError, setMenuError] = useState('');

  // Search State
  const [searchQuery, setSearchQuery] = useState('');
  const [searchResults, setSearchResults] = useState([]);
  const [isSearching, setIsSearching] = useState(false);

  // ── 5. Modals & Cart ───────────────────────────────────
  const [modifierModalItem, setModifierModalItem] = useState(null);
  const [comboModalItem, setComboModalItem] = useState(null);
  const [activeTaxGroup, setActiveTaxGroup] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    const parsed = readScopedJson(
      typeof localStorage !== 'undefined' ? localStorage : null,
      `smart_ordering_sync_settings_${initialSuffix}`,
      null
    );
    return parseSyncSettingsToState(parsed).activeTaxGroup;
  });
  const [cart, setCart] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    const saved = readScopedJson(
      typeof localStorage !== 'undefined' ? localStorage : null,
      `smart_ordering_cart_${initialSuffix}`,
      []
    );
    return Array.isArray(saved) ? saved : [];
  });

  // Payment Methods (loaded & stored per business + location from Sync Settings)
  const [paymentMethods, setPaymentMethods] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    const parsed = readScopedJson(
      typeof localStorage !== 'undefined' ? localStorage : null,
      `smart_ordering_sync_settings_${initialSuffix}`,
      null
    );
    return parseSyncSettingsToState(parsed).paymentMethods;
  });

  const [selectedPaymentMethod, setSelectedPaymentMethod] = useState(() => {
    const initialSuffix = getScopedStorageSuffix(getStoredBusinessId(), getStoredLocationId());
    const parsed = readScopedJson(
      typeof localStorage !== 'undefined' ? localStorage : null,
      `smart_ordering_sync_settings_${initialSuffix}`,
      null
    );
    const methods = parseSyncSettingsToState(parsed).paymentMethods;
    if (methods.length > 0) {
      const cardMethod = methods.find(
        (m) => (m.code && m.code.toLowerCase() === 'card') || m.name.toLowerCase().includes('card')
      );
      if (usesTakeawayPayment && cardMethod) return cardMethod.name;
      return methods[0].name;
    }
    return usesTakeawayPayment ? 'Card' : '';
  });
  const [isPlacingOrder, setIsPlacingOrder] = useState(false);
  const [orderError, setOrderError] = useState('');
  const [recommendedProducts, setRecommendedProducts] = useState([]);
  const [recommendedProductsEnabled, setRecommendedProductsEnabled] = useState(false);

  const observerTarget = useRef(null);
  const committedCartScopeRef = useRef(scopedSuffix);

  // When businessId/locationId changes, switch branch cart cleanly without leaking items across locations
  useEffect(() => {
    if (committedCartScopeRef.current !== scopedSuffix) {
      committedCartScopeRef.current = scopedSuffix;
      const scopedSaved = readScopedJson(
        typeof localStorage !== 'undefined' ? localStorage : null,
        `smart_ordering_cart_${scopedSuffix}`,
        []
      );
      setCart(Array.isArray(scopedSaved) ? scopedSaved : []);

      const scopedSync = readScopedJson(
        typeof localStorage !== 'undefined' ? localStorage : null,
        `smart_ordering_sync_settings_${scopedSuffix}`,
        null
      );
      const parsedSync = parseSyncSettingsToState(scopedSync);
      setActiveTaxGroup(parsedSync.activeTaxGroup);
      setRoundOff(parsedSync.ro);
      setSettings((prev) => ({ ...prev, tax_percentage: parsedSync.taxPct }));
      setPaymentMethods(parsedSync.paymentMethods);

      const scopedTakeaway = readScopedJson(
        typeof sessionStorage !== 'undefined' ? sessionStorage : null,
        `smart_ordering_takeaway_order_${scopedSuffix}`,
        null
      );
      setCompletedTakeawayOrder(scopedTakeaway);
    }
  }, [scopedSuffix]);

  // Sync Cart to location-scoped localStorage
  useEffect(() => {
    if (committedCartScopeRef.current !== scopedSuffix) return;
    try {
      localStorage.setItem(`smart_ordering_cart_${scopedSuffix}`, JSON.stringify(cart));
    } catch { }
  }, [cart, scopedSuffix]);

  // ── Sync Settings API (Tax, Round Off, Payment Mode) ──
  const syncAppSettings = useCallback(async () => {
    try {
      const syncData = await fetchSyncSettings(businessId, locationId);
      if (syncData && syncData.success) {
        const effectiveLoc = locationId || (syncData.location_id ? String(syncData.location_id) : null);
        if (!locationId && effectiveLoc && !getUrlLocationId()) {
          setStoredLocationId(effectiveLoc, { respectUrlLock: true });
        }
        const targetSuffix = getScopedStorageSuffix(businessId || syncData.business_id, effectiveLoc);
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

        const rawGroups = Array.isArray(syncData.tax_groups) ? syncData.tax_groups : [];
        const rawActiveGroupId = syncData.active_tax_group_id ?? syncData.settings?.active_tax_group_id ?? null;
        const parsedActiveGroupId = rawActiveGroupId ? Number(rawActiveGroupId) : null;
        const resolvedActiveGroup = syncData.active_tax_group
          || (parsedActiveGroupId ? rawGroups.find((g) => Number(g.id) === parsedActiveGroupId) || null : null);

        const syncBundle = {
          tax_percentage: taxPct,
          active_tax_group_id: resolvedActiveGroup ? Number(resolvedActiveGroup.id) : parsedActiveGroupId,
          active_tax_group: resolvedActiveGroup,
          round_off_enabled: roEnabled,
          round_off_type: roType,
          round_off_value: roVal,
          payment_methods: smartOrderingMethods,
          synced_at: syncData.synced_at || new Date().toISOString(),
        };

        // Store Tax, Round Off, and Payment Mode per business + location in localStorage
        try {
          localStorage.setItem(`smart_ordering_sync_settings_${targetSuffix}`, JSON.stringify(syncBundle));
        } catch { }

        // Update React state
        setActiveTaxGroup(resolvedActiveGroup);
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

        setPaymentMethods(smartOrderingMethods);
        if (smartOrderingMethods.length > 0) {
          setSelectedPaymentMethod((prev) => {
            const cardMethod = smartOrderingMethods.find(
              (m) => (m.code && m.code.toLowerCase() === 'card') || m.name.toLowerCase().includes('card')
            );
            if (usesTakeawayPayment && cardMethod) return cardMethod.name;
            const stillValid = smartOrderingMethods.some((m) => m.name === prev);
            return stillValid ? prev : (cardMethod ? cardMethod.name : smartOrderingMethods[0].name);
          });
        } else {
          setSelectedPaymentMethod(usesTakeawayPayment ? 'Card' : '');
        }

        return syncBundle;
      }
    } catch (err) {
      console.warn('Sync settings load error:', err);
    }
    return null;
  }, [usesTakeawayPayment, businessId, locationId]);

  // ── 6. Initial Data Loaders ────────────────────────────

  // Settings & Tax
  useEffect(() => {
    async function loadSettings() {
      try {
        await syncAppSettings();

        const data = await fetchCustomerSettings(businessId, locationId);
        if (data && data.success) {
          setSettings((prev) => ({
            ...prev,
            register_with_password: !!data.register_with_password,
            smart_ordering_base_url: data.smart_ordering_base_url || prev.smart_ordering_base_url || '',
            enable_delivery_module: !!data.enable_delivery_module,
          }));
        }

        const taxData = await fetchTaxSettings(businessId, locationId);
        if (taxData && taxData.success && taxData.tax_percentage !== undefined) {
          setSettings((prev) => ({ ...prev, tax_percentage: parseFloat(taxData.tax_percentage) || 5.0 }));
        }
      } catch (err) {
        console.warn('Settings load error:', err);
      }
    }
    loadSettings();
  }, [syncAppSettings, businessId, locationId]);

  // Dynamic QR Validation Helper (only active when a Dynamic QR token is present)
  const validateDynamicQrSession = useCallback(async () => {
    if (!qrToken || isTakeaway) {
      setIsValidatingQr(false);
      return true;
    }

    try {
      const data = await validateDynamicQr(qrToken, tableId, businessId, locationId);
      if (data && data.success && data.valid) {
        if (data.table_id && !tableId) {
          const resolvedTid = String(data.table_id);
          setTableId(resolvedTid);
          try { sessionStorage.setItem('smart_ordering_table_id', resolvedTid); } catch { }
        }
        if (data.business_id) {
          const resolvedBiz = String(data.business_id).trim();
          setBusinessId(resolvedBiz);
          try {
            sessionStorage.setItem('smart_ordering_business_id', resolvedBiz);
            localStorage.setItem('smart_ordering_business_id', resolvedBiz);
          } catch { }
        }
        const resolvedLoc = data.location_id ?? data.table?.location_id;
        const lockedUrlLoc = getUrlLocationId();
        if (resolvedLoc && lockedUrlLoc && String(resolvedLoc) !== String(lockedUrlLoc)) {
          setQrExpiredMessage('QR code does not belong to this location.');
          setQrExpired(true);
          setActiveOrder(null);
          setViewMode('qr_expired');
          return false;
        }
        if (resolvedLoc && !lockedUrlLoc && !locationId) {
          const cleanLoc = String(resolvedLoc).trim();
          setLocationId(cleanLoc);
          setStoredLocationId(cleanLoc, { respectUrlLock: true });
        }
        if (data.table_name || data.table_id) {
          setTableInfo((prev) => ({
            ...(prev || {}),
            id: data.table_id ?? prev?.id ?? tableId,
            table_name: data.table_name ?? prev?.table_name,
            floor_name: data.floor_name ?? prev?.floor_name,
            business_id: data.business_id ?? prev?.business_id,
            location_id: resolvedLoc ?? prev?.location_id,
          }));
        }
        setQrExpired(false);
        return true;
      }

      if (data && (data.valid === false || data.expired === true)) {
        const msg =
          data.code === 'QR_TOKEN_INVALID' || data.code === 'QR_TOKEN_LOCATION_MISMATCH'
            ? (data.message || 'Invalid QR code for this table, business, or location.')
            : (data.message || 'QR Code Expired. Please Scan a New QR Code.');
        setQrExpiredMessage(msg);
        setQrExpired(true);
        setShowAuthModal(false);
        setModifierModalItem(null);
        setComboModalItem(null);
        setActiveOrder(null);
        setViewMode('qr_expired');
        return false;
      }
    } catch (err) {
      console.warn('Dynamic QR validation warning:', err);
    } finally {
      setIsValidatingQr(false);
    }
    return true;
  }, [qrToken, isTakeaway, tableId, businessId, locationId]);

  // Run Dynamic QR token validation immediately on scan / mount
  useEffect(() => {
    if (qrToken && !isTakeaway) {
      validateDynamicQrSession();
    } else {
      setIsValidatingQr(false);
      setQrExpired(false);
    }
  }, [qrToken, isTakeaway, validateDynamicQrSession]);

  // Table Information
  useEffect(() => {
    if (qrExpiredRef.current) {
      return;
    }
    if (viewModeRef.current === 'signup' || viewModeRef.current === 'login') {
      return;
    }

    if (isTakeaway) {
      setTableInfo({ id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' });
      return;
    }

    if (!tableId) {
      // Direct menu or cart navigation without table ID defaults to Takeaway
      if (viewModeRef.current === 'menu' || viewModeRef.current === 'cart' || viewModeRef.current === 'account') {
        setIsTakeaway(true);
        setTableInfo({ id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' });
        try { sessionStorage.setItem('smart_ordering_is_takeaway', 'true'); } catch { }
        return;
      }
      if (viewModeRef.current === 'landing') {
        return;
      }
      setTableInfo(null);
      setViewMode('no_table');
      return;
    }

    async function loadTable() {
      try {
        const data = await fetchTableDetails(tableId, businessId, locationId);
        if (qrExpiredRef.current) return;
        if (data.success && data.table) {
          const lockedUrlLoc = getUrlLocationId() || locationId;
          const tableLoc = data.table.location_id != null ? String(data.table.location_id).trim() : null;
          if (lockedUrlLoc && tableLoc && String(lockedUrlLoc) !== tableLoc) {
            setTableInfo(null);
            if (!qrExpiredRef.current) setViewMode('no_table');
            return;
          }
          setTableInfo(data.table);
          if (data.table.business_id) {
            const tableBiz = String(data.table.business_id).trim();
            setBusinessId(tableBiz);
            try {
              sessionStorage.setItem('smart_ordering_business_id', tableBiz);
              localStorage.setItem('smart_ordering_business_id', tableBiz);
            } catch { }
          }
          if (tableLoc && !lockedUrlLoc) {
            setLocationId(tableLoc);
            setStoredLocationId(tableLoc, { respectUrlLock: true });
          }
          if (data.table.status === 'Reserved' && viewModeRef.current !== 'landing' && viewModeRef.current !== 'menu' && viewModeRef.current !== 'qr_expired') {
            setViewMode('table_reserved');
          }
        } else if (
          data.status === 403 ||
          data.status === 404 ||
          (data.message && (
            data.message.toLowerCase().includes('business') ||
            data.message.toLowerCase().includes('location') ||
            data.message.toLowerCase().includes('not found')
          ))
        ) {
          setTableInfo(null);
          if (!qrExpiredRef.current) setViewMode('no_table');
        } else {
          setTableInfo({ id: tableId, table_name: `Table ${tableId}`, floor_name: 'Dine-In Area' });
        }
      } catch {
        setTableInfo({ id: tableId, table_name: `Table ${tableId}`, floor_name: 'Ground Floor' });
      }
    }
    loadTable();
  }, [tableId, businessId, locationId, isTakeaway]);

  // Active Table Order Check
  const checkActiveOrder = useCallback(async () => {
    if (usesTakeawayPayment || !tableId || viewModeRef.current === 'signup' || viewModeRef.current === 'login') return;
    if (qrExpiredRef.current) return;
    if (isCheckingOrderRef.current) return;
    isCheckingOrderRef.current = true;
    try {
      if (qrToken) {
        const tokenStillValid = await validateDynamicQrSession();
        if (!tokenStillValid) {
          return;
        }
      }
      const data = await fetchActiveTableOrder(tableId, businessId, locationId);
      if (qrExpiredRef.current) return;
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
          setViewMode((current) => (current === 'landing' || current === 'menu_continue' || current === 'menu' || current === 'account' || current === 'qr_expired' ? current : 'current_order'));
        } else {
          setViewMode((current) => (current === 'landing' || current === 'qr_expired' ? current : 'table_occupied'));
        }
      } else {
        // Table has no active order
        setActiveOrder(null);
        if (tableInfoRef.current && tableInfoRef.current.status === 'Reserved') {
          setViewMode((current) => (current === 'landing' || current === 'qr_expired' ? current : 'table_reserved'));
        } else {
          setViewMode((current) => (
            current === 'menu' || current === 'menu_continue' || current === 'cart' || current === 'account' || current === 'qr_expired'
              ? current
              : 'landing'
          ));
        }
      }
    } catch (err) {
      console.warn('Active table order check error:', err);
    } finally {
      isCheckingOrderRef.current = false;
    }
  }, [tableId, usesTakeawayPayment, businessId, locationId, qrToken, validateDynamicQrSession]);

useEffect(() => {
  checkActiveOrder();
}, [checkActiveOrder]);

// Passive 30 s fallback poll — primary updates arrive via Socket.IO;
// this catches any edge cases where a push was missed (e.g. mid-reconnect).
useEffect(() => {
  if (usesTakeawayPayment || !tableId) return;
  const interval = setInterval(() => {
    checkActiveOrder();
  }, 30000);
  return () => clearInterval(interval);
}, [tableId, usesTakeawayPayment, checkActiveOrder]);

// Real-time Socket.IO — only active when Delivery module is enabled
useEffect(() => {
  if (usesTakeawayPayment || !tableId || !settings.enable_delivery_module) {
    // Module is OFF: disconnect any leftover socket and skip.
    disconnectTableSocket();
    return;
  }

  // Register snapshot sync on every reconnect (catches missed events).
  onTableSocketReconnect(checkActiveOrder);

  // Listen for real-time table events (pre-validated for table & business_id in socket.js).
  const handleOrderUpdated = (payload) => {
    if (!isAuthorizedTableEvent(payload)) return;
    checkActiveOrder();
  };
  const handleOrderCompleted = (payload) => {
    if (!isAuthorizedTableEvent(payload)) return;
    checkActiveOrder();
  };
  const handleTableUpdated = (updatedTable) => {
    if (!isAuthorizedTableEvent(updatedTable)) return;
    const updatedTableId = updatedTable.id ?? updatedTable.table_id;
    if (updatedTableId != null && String(updatedTableId) === String(tableId)) {
      setTableInfo((prev) => ({ ...prev, ...updatedTable }));
      if (updatedTable.status === 'Reserved') {
        setViewMode('table_reserved');
      } else if (updatedTable.status === 'Available') {
        setViewMode((current) => (current === 'table_reserved' ? 'landing' : current));
      }
    }
  };
  const handleKitchenReady = (data) => {
    if (!isAuthorizedTableEvent(data)) return;
    checkActiveOrder();
    console.log('Kitchen ready event:', data);
  };

  onTableEvent('table_order.updated', handleOrderUpdated);
  onTableEvent('table_order.completed', handleOrderCompleted);
  onTableEvent('table.updated', handleTableUpdated);
  onTableEvent('kitchen_ticket_ready', handleKitchenReady);

  connectTableSocket(tableId, businessId, locationId);

  // Snapshot sync when tab/phone screen returns to foreground.
  const handleVisibilityChange = () => {
    if (document.visibilityState === 'visible') {
      checkActiveOrder();
    }
  };
  document.addEventListener('visibilitychange', handleVisibilityChange);

  return () => {
    offTableSocketReconnect(checkActiveOrder);
    offTableEvent('table_order.updated', handleOrderUpdated);
    offTableEvent('table_order.completed', handleOrderCompleted);
    offTableEvent('table.updated', handleTableUpdated);
    offTableEvent('kitchen_ticket_ready', handleKitchenReady);
    document.removeEventListener('visibilitychange', handleVisibilityChange);
    disconnectTableSocket();
  };
}, [tableId, usesTakeawayPayment, settings.enable_delivery_module, checkActiveOrder, businessId, locationId]);

// Payment Methods (always synced exclusively from Admin Panel Smart Ordering config)
const loadPaymentMethods = useCallback(async () => {
  try {
    const pmData = await fetchPaymentMethods(businessId, locationId);
    if (pmData.success && Array.isArray(pmData.payment_methods)) {
      const methods = pmData.payment_methods;
      setPaymentMethods(methods);
      setSelectedPaymentMethod((prev) => {
        if (methods.length === 0) return usesTakeawayPayment ? 'Card' : '';
        const cardMethod = methods.find(
          (m) => (m.code && m.code.toLowerCase() === 'card') || m.name.toLowerCase().includes('card')
        );
        if (usesTakeawayPayment && cardMethod) return cardMethod.name;
        const stillValid = methods.some((m) => m.name === prev);
        return stillValid ? prev : (cardMethod ? cardMethod.name : methods[0].name);
      });
    } else {
      setPaymentMethods([]);
      setSelectedPaymentMethod(usesTakeawayPayment ? 'Card' : '');
    }
  } catch (err) {
    console.warn('Payment methods load error:', err);
  }
}, [usesTakeawayPayment, businessId, locationId]);

// Categories & Payment Methods
useEffect(() => {
  async function loadCatalogs() {
    try {
      const catData = await fetchCategories(businessId, locationId);
      if (catData.success && Array.isArray(catData.categories)) {
        setCategories(catData.categories);
      } else {
        setCategories([]);
      }
    } catch (err) {
      console.warn('Catalog load error:', err);
    }
  }
  loadCatalogs();
  loadPaymentMethods();
}, [businessId, locationId, loadPaymentMethods]);

// ── Load Tax, Rounding & Payment Methods via New Dedicated Cart Config API when Navigating to Cart ──
const [isLoadingCartConfig, setIsLoadingCartConfig] = useState(false);
const [cartConfigError, setCartConfigError] = useState(null);

const loadCartConfig = useCallback(async () => {
  setIsLoadingCartConfig(true);
  setCartConfigError(null);

  try {
    const configData = await fetchCartConfig(businessId, locationId);

    if (!configData) {
      throw new Error('Cart Config API returned an empty response.');
    }

    if (configData.success === false) {
      const errorMsg = configData.message || configData.error || 'Failed to load checkout settings.';
      throw new Error(errorMsg);
    }

    // 1. Tax configuration & active Tax Group
    const parsedTax = Number.isFinite(parseFloat(configData.tax_percentage))
      ? parseFloat(configData.tax_percentage)
      : 5.0;
    const rawGroups = Array.isArray(configData.tax_groups) ? configData.tax_groups : [];
    const rawActiveGroupId = configData.active_tax_group_id ?? null;
    const parsedActiveGroupId = rawActiveGroupId ? Number(rawActiveGroupId) : null;
    const resolvedActiveGroup = configData.active_tax_group
      || (parsedActiveGroupId ? rawGroups.find((g) => Number(g.id) === parsedActiveGroupId) || null : null);

    // 2. Rounding configuration
    const roEnabled = configData.round_off_enabled !== undefined
      ? (configData.round_off_enabled === true || configData.round_off_enabled === 'true' || configData.round_off_enabled === 1)
      : Boolean(configData.round_off?.enabled);

    const roType = configData.round_off_type || configData.round_off?.type || 'Round Up';
    const roVal = parseFloat(configData.round_off_value || configData.round_off?.value) || 0.05;

    // 3. Available payment methods (Filtered for Smart Ordering by the API)
    const methods = Array.isArray(configData.payment_methods) ? configData.payment_methods : [];

    // Update state
    setActiveTaxGroup(resolvedActiveGroup);
    setSettings((prev) => ({
      ...prev,
      tax_percentage: parsedTax,
    }));

    setRoundOff({
      enabled: roEnabled,
      type: roType,
      value: roVal,
    });

    setPaymentMethods(methods);
    setSelectedPaymentMethod((prev) => {
      if (methods.length === 0) return usesTakeawayPayment ? 'Card' : '';
      const cardMethod = methods.find(
        (m) => (m.code && m.code.toLowerCase() === 'card') || m.name.toLowerCase().includes('card')
      );
      if (usesTakeawayPayment && cardMethod) return cardMethod.name;
      const stillValid = methods.some((m) => m.name === prev);
      return stillValid ? prev : (cardMethod ? cardMethod.name : methods[0].name);
    });

    // Store in location-scoped localStorage for offline caching
    const effectiveLoc = locationId || (configData.location_id ? String(configData.location_id) : null);
    const targetSuffix = getScopedStorageSuffix(businessId || configData.business_id, effectiveLoc);
    const cartBundle = {
      tax_percentage: parsedTax,
      active_tax_group_id: resolvedActiveGroup ? Number(resolvedActiveGroup.id) : parsedActiveGroupId,
      active_tax_group: resolvedActiveGroup,
      round_off_enabled: roEnabled,
      round_off_type: roType,
      round_off_value: roVal,
      payment_methods: methods,
      synced_at: new Date().toISOString(),
    };
    try {
      localStorage.setItem(`smart_ordering_sync_settings_${targetSuffix}`, JSON.stringify(cartBundle));
    } catch { }

    setIsLoadingCartConfig(false);
    setCartConfigError(null);
    return cartBundle;
  } catch (err) {
    console.error('Error loading cart configuration via Cart Config API:', err);
    const message = err.message || 'An unexpected error occurred while loading checkout settings.';
    setCartConfigError({
      api: 'Cart Config API (/api/smart-order/cart-config)',
      message: message,
    });
    setIsLoadingCartConfig(false);
    return null;
  }
}, [usesTakeawayPayment, businessId, locationId]);

// Load Tax, Rounding & Payment Methods via Cart Config API whenever navigating to Cart
useEffect(() => {
  if (viewMode === 'cart') {
    loadCartConfig();
  }
}, [viewMode, loadCartConfig]);

// Products Loader (20 per load)
const loadProducts = useCallback(async (pageNum = 1, categoryId = 'all', append = false) => {
  try {
    if (pageNum === 1) {
      setIsLoadingProducts(true);
      setMenuError('');
    } else {
      setIsLoadingMore(true);
    }

    const data = await fetchProducts({ page: pageNum, limit: 20, categoryId, businessId, locationId });

    if (data && data.success && Array.isArray(data.products)) {
      setMenuError('');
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
      if (!append) {
        setProducts([]);
        setMenuError(data?.message || 'Network error connecting to restaurant server. Please check your connection and try again.');
      }
      setHasMore(false);
    }
  } catch (err) {
    console.error('Products load error:', err);
    if (!append) {
      setProducts([]);
      setMenuError('Network error connecting to restaurant server. Please check your connection and try again.');
    }
  } finally {
    setIsLoadingProducts(false);
    setIsLoadingMore(false);
  }
}, [businessId, locationId]);

const handleRetryMenu = useCallback(() => {
  setMenuError('');
  setIsLoadingProducts(true);
  loadProducts(1, selectedCategory, false);
  if (!categories || categories.length === 0) {
    fetchCategories(businessId, locationId)
      .then((catData) => {
        if (catData?.success && Array.isArray(catData.categories)) {
          setCategories(catData.categories);
        }
      })
      .catch(() => { });
  }
}, [selectedCategory, businessId, locationId, loadProducts, categories]);

useEffect(() => {
  setPage(1);
  setHasMore(true);
  loadProducts(1, selectedCategory, false);
}, [selectedCategory, businessId, locationId, loadProducts]);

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
      const data = await searchProducts(searchQuery.trim(), businessId, locationId);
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
}, [searchQuery, businessId, locationId]);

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

const handleAddToCart = (product, selectionOrModifiers = null) => {
  const isCombo = product.product_type === 'combo';
  let modifierEntries = [];
  let comboSelections = [];
  let legacyModifiers = [];
  let addQty = 1;

  if (Array.isArray(selectionOrModifiers)) {
    legacyModifiers = selectionOrModifiers;
  } else if (selectionOrModifiers && typeof selectionOrModifiers === 'object') {
    modifierEntries = Array.isArray(selectionOrModifiers.modifierEntries)
      ? selectionOrModifiers.modifierEntries
      : [];
    comboSelections = Array.isArray(selectionOrModifiers.comboSelections)
      ? selectionOrModifiers.comboSelections
      : [];
    legacyModifiers = Array.isArray(selectionOrModifiers.legacyModifiers)
      ? selectionOrModifiers.legacyModifiers
      : [];
    addQty = Math.max(1, parseInt(selectionOrModifiers.quantity, 10) || 1);
  }

  let modifiersTotal = 0;
  if (comboSelections.length > 0) {
    for (const ci of comboSelections) {
      for (const m of ci.modifiers || []) {
        modifiersTotal += (parseFloat(m.unit_price) || 0) * (parseInt(m.quantity, 10) || 1);
      }
    }
  } else if (modifierEntries.length > 0) {
    for (const m of modifierEntries) {
      modifiersTotal += (parseFloat(m.unit_price) || 0) * (parseInt(m.quantity, 10) || 1);
    }
  } else if (legacyModifiers.length > 0) {
    for (const m of legacyModifiers) {
      modifiersTotal += parseFloat(m.price) || 0;
    }
  }
  modifiersTotal = round2(modifiersTotal);

  const basePrice = round2(parseFloat(product.price) || 0);
  const unitPrice = round2(basePrice + modifiersTotal);
  const cartKey = buildCartSignature({
    product,
    unitPrice,
    modifierEntries,
    comboSelections,
    legacyModifiers,
  });

  setCart((prev) => {
    const existingIndex = prev.findIndex((item) => item.cartKey === cartKey);
    if (existingIndex !== -1) {
      const updated = [...prev];
      const nextQty = updated[existingIndex].quantity + addQty;
      updated[existingIndex] = {
        ...updated[existingIndex],
        quantity: nextQty,
        total: round2(nextQty * updated[existingIndex].unitPrice),
      };
      return updated;
    }
    return [
      ...prev,
      {
        cartKey,
        product_id: product.id,
        product_name: product.name,
        product_type: product.product_type || (isCombo ? 'combo' : 'normal'),
        base_price: basePrice,
        modifiersTotal,
        unitPrice,
        quantity: addQty,
        total: round2(unitPrice * addQty),
        modifier_entries: modifierEntries,
        combo_selections: comboSelections,
        modifiers: legacyModifiers,
        combo_items: product.combo_items || [],
      },
    ];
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
  activeTaxGroup,
  roundOff,
});
const cartSubtotal = cartTotals.subtotal;
const cartTaxAmt = cartTotals.taxAmount;
const cartTaxBreakdown = cartTotals.taxBreakdown || [];
const cartTaxGroupName = cartTotals.taxGroupName || null;
const cartTaxGroupId = cartTotals.taxGroupId || null;
const cartEffectiveTaxPercentage = cartTotals.taxPercentage;
const cartOriginalAmt = cartTotals.originalAmount;
const cartRoundOffAmt = cartTotals.roundOffAmount;
const cartRoundOffType = cartTotals.roundOffType;
const hasRoundOff = cartTotals.hasRoundOff;
const cartPayableAmt = cartTotals.payableAmount;
const cartGrandTotal = cartTotals.payableAmount;
const cartItemCount = cart.reduce((sum, item) => sum + item.quantity, 0);

const handlePlaceOrder = async (overridePaymentMethod) => {
  if (cart.length === 0) return;
  if (!customer) {
    setShowAuthModal(true);
    setAuthError('Please sign in or register to place your order.');
    return;
  }

  const effectivePayment = (typeof overridePaymentMethod === 'string' && overridePaymentMethod.trim())
    ? overridePaymentMethod.trim()
    : selectedPaymentMethod;

  const validPayment = paymentMethods.find((m) => m.name === effectivePayment);
  if (usesTakeawayPayment && !validPayment) {
    setOrderError(
      paymentMethods.length === 0
        ? 'No payment methods are currently available for Smart Ordering. Please contact restaurant staff.'
        : 'Please select a valid payment method before placing your order.'
    );
    return;
  }

  if (effectivePayment && effectivePayment !== selectedPaymentMethod) {
    setSelectedPaymentMethod(effectivePayment);
  }

  setIsPlacingOrder(true);
  setOrderError('');

  try {
    const orderItemsPayload = cart.map((item) => buildOrderItemPayload(item));

    // ── Takeaway & Static QR Flow: POS Quick Sale Completion ──
    if (usesTakeawayPayment) {
      const chosenPayment = validPayment ? validPayment.name : (effectivePayment || 'Card');
      const takeawayPayload = {
        business_id: businessId || null,
        location_id: locationId ? Number(locationId) : null,
        channel: 'Smart Ordering',
        customer_id: customer?.id || null,
        customer_name: customer?.name || null,
        customer_phone: customer?.phone || null,
        payment_method: chosenPayment,
        items: orderItemsPayload,
        subtotal: cartSubtotal,
        tax_percentage: cartEffectiveTaxPercentage,
        tax_group_id: cartTaxGroupId,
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
        const completedOrderPayload = {
          ...data.order,
          is_takeaway: Boolean(isTakeaway),
        };
        setCart([]);
        setCompletedTakeawayOrder(completedOrderPayload);
        try {
          sessionStorage.setItem(`smart_ordering_takeaway_order_${scopedSuffix}`, JSON.stringify(completedOrderPayload));
        } catch { }
        setViewMode('takeaway_success');
      } else {
        setOrderError(data?.message || 'Network error connecting to restaurant server. Please check your connection and try again.');
      }
      return;
    }

    // ── Dine-In Table Flow: Kitchen In ──
    if (qrToken) {
      const tokenStillValid = await validateDynamicQrSession();
      if (!tokenStillValid) {
        setOrderError('QR Code Expired. Please Scan a New QR Code.');
        return;
      }
    }

    const effectiveOrderLoc = locationId || tableInfo?.location_id || null;
    const payload = {
      business_id: businessId || tableInfo?.business_id || null,
      ...(effectiveOrderLoc ? { location_id: Number(effectiveOrderLoc) } : {}),
      table_id: tableId,
      table_name: tableInfo?.table_name || `Table ${tableId}`,
      floor_id: tableInfo?.floor_id || null,
      floor_name: tableInfo?.floor_name || 'Ground Floor',
      customer_id: customer?.id || null,
      customer_name: customer?.name || null,
      customer_phone: customer?.phone || null,
      payment_method: validPayment ? validPayment.name : 'Cash',
      items: orderItemsPayload,
      subtotal: cartSubtotal,
      tax_percentage: cartEffectiveTaxPercentage,
      tax_group_id: cartTaxGroupId,
      tax_amount: cartTaxAmt,
      original_amount: cartOriginalAmt,
      round_off_amount: cartRoundOffAmt,
      round_off_type: cartRoundOffType,
      payable_amount: cartPayableAmt,
      grand_total: cartGrandTotal,
      order_type: 'DineIn',
      order_status: 'KitchenIn',
      ...(qrToken ? { qr_token: qrToken } : {}),
    };

    const data = await submitTableOrder(tableId, payload, token);

    if (data.success && data.order) {
      setCart([]);
      setActiveOrder(data.order);
      setViewMode('current_order');
    } else if (
      data &&
      (data.expired === true ||
        data.code === 'QR_TOKEN_EXPIRED' ||
        data.code === 'QR_TOKEN_INVALID' ||
        data.code === 'QR_TOKEN_NOT_FOUND')
    ) {
      const msg = data.message || 'QR Code Expired. Please Scan a New QR Code.';
      setQrExpiredMessage(msg);
      setQrExpired(true);
      setActiveOrder(null);
      setOrderError(msg);
      setViewMode('qr_expired');
    } else {
      setOrderError(data?.message || 'Network error connecting to restaurant server. Please check your connection and try again.');
    }
  } catch (err) {
    console.error('Order placement error:', err);
    setOrderError('Network error connecting to restaurant server. Please check your connection and try again.');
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
      business_id: businessId || tableInfo?.business_id || undefined,
      ...(locationId ? { location_id: Number(locationId) } : {}),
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

    if (!usesTakeawayPayment) {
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
  if (usesTakeawayPayment) {
    navigateTo('/menu');
  } else {
    navigateTo(tableId ? '/menu' : '/');
    checkActiveOrder();
  }
};

// ── 8b. Sign-Up & Login Page Handlers (/signup & /login) ──
const handleRegisterSuccess = ({ phone, password }) => {
  setAuthPrefill({ phone, password });
  setAuthNotice('Registration successful! Please log in with your newly created credentials.');
  navigateTo('/login');
};

const handleGoToLogin = () => {
  setAuthNotice('');
  navigateTo('/login');
};

const handleGoToSignUp = () => {
  setAuthNotice('');
  navigateTo('/signup');
};

const handleLoginSuccess = async (loggedInCustomer, authToken) => {
  setCustomer(loggedInCustomer);
  setToken(authToken);
  try {
    localStorage.setItem('smart_ordering_customer', JSON.stringify(loggedInCustomer));
    localStorage.setItem('smart_ordering_token', authToken);
  } catch { }

  // Fetch and store latest Tax, Round Off and Payment Mode
  await syncAppSettings();

  // Check if table or takeaway mode
  if (tableId) {
    setIsTakeaway(false);
    try {
      sessionStorage.setItem('smart_ordering_table_id', tableId);
      sessionStorage.removeItem('smart_ordering_is_takeaway');
    } catch { }
  } else {
    setIsTakeaway(true);
    setTableInfo({ id: null, table_name: 'Takeaway', floor_name: 'Takeaway / Pickup' });
    try {
      sessionStorage.setItem('smart_ordering_is_takeaway', 'true');
      sessionStorage.removeItem('smart_ordering_table_id');
    } catch { }
  }

  setAuthNotice('');
  if (qrToken && tableId && !(await validateDynamicQrSession())) {
    return;
  }
  // Route cleanly to /menu with NO table id or takeaway in the URL!
  navigateTo('/menu', { replace: true });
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

const effectiveViewMode = (qrExpired || viewMode === 'qr_expired') ? 'qr_expired' : viewMode;
const isLandingView = !isValidatingQr && (effectiveViewMode === 'landing' || effectiveViewMode === 'table_available');
const isFullBleedView = isLandingView || effectiveViewMode === 'login';

return (
  <div className={`app-container ${isLandingView ? 'app-container-landing' : ''} ${isFullBleedView ? 'app-container-fullbleed' : ''}`}>
    {/* ── HEADER ── */}
      {!isValidatingQr &&
    effectiveViewMode !== 'landing' &&
    effectiveViewMode !== 'table_available' &&
    effectiveViewMode !== 'login' &&
    effectiveViewMode !== 'qr_expired' && (
    <Header
      logoUrl={logoUrl}
      config={headlineConfig}
      tableId={tableId}
      tableNameDisplay={tableNameDisplay}
      customer={customer}
      isTakeaway={isTakeaway || effectiveViewMode === 'signup'}
      onOpenAccount={() => {
        if (customer) {
          navigateTo('/account');
        } else {
          setShowAuthModal(true);
        }
      }}
      onOpenAuth={() => setShowAuthModal(true)}
      onOpenMenu={() => navigateTo('/menu')}
    />
      )}

    {/* ── MAIN CONTENT ── */}
      {
        isValidatingQr?(
        <main className = "main-content" style = {{ display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', minHeight: '70vh', gap: '14px' }} >
          <span className="spinner-primary" style={{ width: '32px', height: '32px', borderWidth: '3px' }} />
          <div style={{ fontSize: '14px', fontWeight: 600, color: 'var(--text-muted, #64748b)' }}>
            Validating table QR code...
          </div>
        </main>
) : effectiveViewMode === 'qr_expired' ? (
  <main className="main-content">
    <QrExpiredView message={qrExpiredMessage} />
  </main>
) : isLandingView ? (
  <main className="main-content-landing">
    {/* State: Landing Page (Default on fresh QR scan / unauthenticated / Table Available) */}
    <LandingView
      landingImageUrl={landingImageUrl}
      logoUrl={logoUrl}
      isTakeaway={isTakeaway}
      tableNameDisplay={tableNameDisplay}
        onStartOrder = { async() => {
              if (qrToken && !(await validateDynamicQrSession())) {
                return;
              }
    if (customer) {
      navigateTo('/menu');
              } else {
      navigateTo('/login');
              }
            }}
          />
  </main>
): effectiveViewMode === 'login' ? (
  <main className="main-content-fullbleed">
    {/* State: Login Page (/?login) */}
    <LoginView
      landingImageUrl={landingImageUrl}
      logoUrl={logoUrl}
      isTakeaway={isTakeaway}
      tableNameDisplay={tableNameDisplay}
      registerWithPassword={settings.register_with_password}
      initialPhone={authPrefill.phone}
      initialPassword={authPrefill.password}
      registrationNotice={authNotice}
      businessId={businessId}
      locationId={locationId}
      onLoginSuccess={handleLoginSuccess}
      onGoToSignUp={handleGoToSignUp}
      onBackToLanding={() => navigateTo('/')}
    />
  </main>
) : (
  <main className={`main-content ${(viewMode === 'menu' || viewMode === 'menu_continue') ? 'menu-main-content' : ''}`}>
    {/* State: Sign-Up Page (/?signup) */}
    {viewMode === 'signup' && (
      <SignUpView
        businessId={businessId}
        locationId={locationId}
        registerWithPassword={settings.register_with_password}
        onRegisterSuccess={handleRegisterSuccess}
        onGoToLogin={handleGoToLogin}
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
        onContinueOrdering={() => navigateTo('/menu')}
      />
    )}

    {/* State 4: Product Menu (20 per load & Search) */}
    {(viewMode === 'menu' || viewMode === 'menu_continue') && (
      <MenuOrderingView
        key={`menu-page-${viewMode}`}
        activeOrder={activeOrder}
        config={headlineConfig}
        banners={displayAssets?.banner_images || []}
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
        onViewActiveOrder={() => navigateTo('/order')}
        cartCount={cartItemCount}
        cartTotal={cartGrandTotal}
        onViewCart={() => navigateTo('/cart')}
        observerTargetRef={observerTarget}
        menuError={menuError}
        onRetryMenu={handleRetryMenu}
      />
    )}

    {/* State 4b: Dedicated Cart Page (Section 6.6) */}
    {viewMode === 'cart' && (
      <CartView
        key="cart-page-view"
        businessId={businessId}
        locationId={locationId}
        isTakeaway={isTakeaway}
        useTakeawayPaymentFlow={usesTakeawayPayment}
        tableNameDisplay={tableNameDisplay}
        activeOrder={activeOrder}
        customer={customer}
        cart={cart}
        cartSubtotal={cartSubtotal}
        cartTaxAmt={cartTaxAmt}
        cartTaxBreakdown={cartTaxBreakdown}
        cartOriginalAmt={cartOriginalAmt}
        cartRoundOffAmt={cartRoundOffAmt}
        cartRoundOffType={cartRoundOffType}
        hasRoundOff={hasRoundOff}
        cartPayableAmt={cartPayableAmt}
        cartGrandTotal={cartGrandTotal}
        taxGroupName={cartTaxGroupName}
        taxPercentage={cartEffectiveTaxPercentage}
        paymentMethods={paymentMethods}
        selectedPaymentMethod={selectedPaymentMethod}
        onSelectPaymentMethod={setSelectedPaymentMethod}
        onUpdateCartQty={handleUpdateCartQty}
        onPlaceOrder={handlePlaceOrder}
        isPlacingOrder={isPlacingOrder}
        orderError={orderError}
        isLoadingConfig={isLoadingCartConfig}
        configError={cartConfigError}
        onRetryConfig={loadCartConfig}
        onBackToMenu={() => navigateTo('/menu')}
        recommendedProducts={recommendedProducts}
        recommendedProductsEnabled={recommendedProductsEnabled}
        onAddToCart={handleAddToCart}
        onOpenModifierModal={setModifierModalItem}
        onOpenComboModal={setComboModalItem}
      />
    )}

    {/* State 5: Customer Account & Sign Out View */}
    {viewMode === 'account' && (
      <AccountView
        key="account-page-view"
        customer={customer}
        token={token}
        tableNameDisplay={tableNameDisplay}
        tableId={tableId}
        businessId={businessId}
        locationId={locationId}
        isTakeaway={isTakeaway}
        onLogout={handleLogout}
        onUpdateCustomer={(updated) => {
          setCustomer(updated);
          localStorage.setItem('smart_ordering_customer', JSON.stringify(updated));
        }}
        onBackToMenu={() => navigateTo('/menu')}
      />
    )}

    {/* State 5b: Customer Order History View */}
    {viewMode === 'orders' && (
      <OrdersView
        key="orders-page-view"
        customer={customer}
        token={token}
        businessId={businessId}
        locationId={locationId}
        tableNameDisplay={tableNameDisplay}
        onOpenAuth={() => setShowAuthModal(true)}
        onBackToMenu={() => navigateTo('/menu')}
        onViewActiveOrder={(ord) => {
          if (!usesTakeawayPayment && activeOrder && activeOrder.id === ord.id) {
            navigateTo('/order');
          } else {
            navigateTo('/menu');
          }
        }}
      />
    )}

    {/* State 6: Takeaway Order Completed Success View */}
    {viewMode === 'takeaway_success' && completedTakeawayOrder && (
      <TakeawayOrderSuccessView
        order={completedTakeawayOrder}
        isTakeaway={isTakeaway}
        onStartNewOrder={() => {
          setCompletedTakeawayOrder(null);
          try {
            sessionStorage.removeItem(`smart_ordering_takeaway_order_${scopedSuffix}`);
          } catch { }
          setCart([]);
          navigateTo('/menu');
        }}
      />
    )}
  </main>
)}

{/* ── FIXED BOTTOM NAVIGATION (Menu | Cart | Account) ── */ }
    {!isValidatingQr &&
      !qrExpired &&
      (tableId || isTakeaway) &&
      effectiveViewMode !== 'landing' &&
      effectiveViewMode !== 'table_available' &&
      effectiveViewMode !== 'no_table' &&
      effectiveViewMode !== 'table_reserved' &&
      effectiveViewMode !== 'qr_expired' &&
      effectiveViewMode !== 'signup' &&
      effectiveViewMode !== 'login' && (
        <BottomNav
          currentView={viewMode}
          cartItemCount={cartItemCount}
          hasActiveOrder={!usesTakeawayPayment && !!activeOrder}
          onNavigateMenu={() => {
            navigateTo('/menu');
          }}
          onNavigateCart={() => {
            if (cart.length > 0) {
              navigateTo('/cart');
            } else if (!usesTakeawayPayment && activeOrder) {
              navigateTo('/order');
            } else {
              navigateTo('/cart');
            }
          }}
          onNavigateOrders={() => {
            navigateTo('/orders');
          }}
          onNavigateAccount={() => {
            if (customer) {
              navigateTo('/account');
            } else {
              setShowAuthModal(true);
            }
          }}
        />
      )
}

{/* ── MODALS ── */ }
{
  modifierModalItem && (
    <ModifierModal
      product={modifierModalItem}
      onClose={() => setModifierModalItem(null)}
      onAddCustomized={handleAddToCart}
    />
  )
}

{
  comboModalItem && (
    <ComboModal
      product={comboModalItem}
      onClose={() => setComboModalItem(null)}
      onAddCombo={handleAddToCart}
    />
  )
}

{
  showAuthModal && (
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
  )
}
    </div >
  );
}

function App() {
  const pathname = typeof window !== 'undefined' ? window.location.pathname.toLowerCase() : '';
  if (isSuperAdminPath(pathname)) {
    return <SuperAdminApp />;
  }
  if (pathname.startsWith('/admin/portal')) {
    return <AdminPortalApp />;
  }
  return <SmartOrderingApp />;
}

export default App;
