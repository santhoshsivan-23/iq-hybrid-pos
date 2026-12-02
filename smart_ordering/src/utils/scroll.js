/**
 * Independent Page Navigation & Scroll Restoration Management
 * Ensures every page navigation opens cleanly from the top (scrollTop: 0)
 * and eliminates carry-over of previous page scroll positions.
 */

// Disable browser's automatic history scroll restoration globally
if (typeof window !== 'undefined' && 'scrollRestoration' in window.history) {
  try {
    window.history.scrollRestoration = 'manual';
  } catch { }
}

export function resetPageScroll() {
  if (typeof window === 'undefined') return;

  // 1. Enforce manual scroll restoration
  if ('scrollRestoration' in window.history) {
    try {
      window.history.scrollRestoration = 'manual';
    } catch { }
  }

  // 2. Immediate instant scroll reset
  try {
    window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
  } catch {
    window.scrollTo(0, 0);
  }

  if (document.documentElement) {
    document.documentElement.scrollTop = 0;
  }
  if (document.body) {
    document.body.scrollTop = 0;
  }

  // 3. Reset any container-level scrolling areas
  const scrollContainers = document.querySelectorAll(
    '.main-content, .cart-page-container, .menu-ordering-view, .app-container'
  );
  scrollContainers.forEach((el) => {
    if (el && el.scrollTop > 0) {
      el.scrollTop = 0;
    }
  });

  // 4. Double-check on next animation frame after React commits DOM update
  window.requestAnimationFrame(() => {
    try {
      window.scrollTo(0, 0);
    } catch { }
    if (document.documentElement) document.documentElement.scrollTop = 0;
    if (document.body) document.body.scrollTop = 0;
  });

  // 5. Fallback micro-delay for async layout reflow
  setTimeout(() => {
    if (window.scrollY > 0 || (document.documentElement && document.documentElement.scrollTop > 0)) {
      try {
        window.scrollTo(0, 0);
      } catch { }
      if (document.documentElement) document.documentElement.scrollTop = 0;
      if (document.body) document.body.scrollTop = 0;
    }
  }, 10);
}
