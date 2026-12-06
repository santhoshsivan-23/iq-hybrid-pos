/**
 * Page shell for the signed-in portal pages: access guard, sidebar, and the
 * modal/confirm plumbing both pages share.
 */

(function (global) {
  'use strict';

  var Session = global.Portal.Session;
  var escapeHtml = global.Portal.escapeHtml;
  var initials = global.Portal.initials;

  /**
   * Admin Panel sections.
   *
   * Dashboard first: an Admin signing in lands there rather than on Terminal
   * Management, which is now one module among several rather than the whole
   * portal.
   *
   * Labelled in words, with no icons. A pictograph that has to be decoded is
   * worse than no pictograph, and the set that was here — a monitor, two
   * people — was already carrying meanings only its author knew.
   */
  var NAV = [
    { key: 'dashboard', label: 'Dashboard', href: 'dashboard.html', icon: '📊' },
    { key: 'sales', label: 'Sales', href: 'sales.html', icon: '💳' },
    { key: 'reports', label: 'Reports', href: 'reports.html', icon: '📑' },
    { key: 'analytics', label: 'Analytics Dashboard', href: 'analytics.html', icon: '📈' },
    { key: 'business-details', label: 'Business Details', href: 'business-details.html', icon: '🏢' },
    { key: 'business-settings', label: 'Business Settings', href: 'business-settings.html', icon: '⚙️' },
    { key: 'customer-settings', label: 'Customer Settings', href: 'customer-settings.html', isSubItem: true, icon: '👥' },
    { key: 'tables', label: 'Tables & QR Codes', href: 'tables.html', icon: '🪑' },
    {
      key: 'smart-ordering',
      label: 'Smart Ordering',
      icon: '📱',
      children: [
        { key: 'smart-ordering-qr', label: 'Generate QR', href: 'smart-ordering.html' },
        { key: 'smart-ordering-banners', label: 'Banner Image', href: 'smart-ordering-banners.html' },
        { key: 'smart-ordering-config', label: 'Smart Ordering', href: 'smart-ordering-config.html' },
      ],
    },
    { key: 'customers', label: 'Customers', href: 'customers.html', icon: '👥' },
    { key: 'customer-credits', label: 'View Credits', href: 'customer-credits.html', isSubItem: true, icon: '💰' },
    { key: 'coupons', label: 'Coupon Management', href: 'coupons.html', icon: '🏷️' },
    {
      key: 'product-management',
      label: 'Product Management',
      icon: '📦',
      children: [
        { key: 'categories', label: 'Category Management', href: 'categories.html' },
        { key: 'products', label: 'Product Inventory', href: 'products.html' },
        { key: 'modifiers', label: 'Add Modifier', href: 'modifiers.html' },
        { key: 'modifier-sets', label: 'Modifier Set', href: 'modifier-sets.html' },
      ],
    },
    { key: 'printers', label: 'Printers', href: 'printers.html', icon: '🖨️' },
    { key: 'printer-groups', label: 'Printer Groups', href: 'printer-groups.html', icon: '🖨️' },
    { key: 'terminals', label: 'Terminal Management', href: 'terminals.html', icon: '🖥️' },
    {
      key: 'sales-commission-nav',
      label: 'Sales Commission',
      icon: '💰',
      children: [
        { key: 'sales-commission', label: 'Business Sales Commission Configuration', href: 'sales-commission.html' },
        { key: 'commission-groups', label: 'Commission Groups', href: 'commission-groups.html' },
      ],
    },
    { key: 'users', label: 'Users', href: 'users.html', icon: '👤' },
  ];

  /** Where an Admin belongs after signing in, and after any redirect home. */
  var HOME = 'dashboard.html';

  /**
   * Blocks the page unless there is a session for an Admin.
   *
   * This is convenience, not security — the API re-checks the token and role on
   * every request, so a user who edits localStorage gets an empty page and 403s
   * rather than access.
   */
  function guard() {
    var session = Session.read();

    if (!session || !session.token) {
      location.replace('index.html');
      return null;
    }

    if (!session.user || session.user.role !== 'Admin') {
      Session.clear();
      location.replace('index.html?denied=1');
      return null;
    }

    return session.user;
  }

  function renderSidebar(activeKey, user) {
    var root = document.getElementById('sidebar-root');
    if (!root) return;

    // Normalize legacy smart-ordering key to sub-option smart-ordering-qr
    var currentKey = (activeKey === 'smart-ordering') ? 'smart-ordering-qr' : activeKey;

    // Determine current active module name and icon
    var activeItemLabel = 'Dashboard';
    var activeItemIcon = '📊';
    for (var n = 0; n < NAV.length; n++) {
      if (NAV[n].key === currentKey) {
        activeItemLabel = NAV[n].label;
        activeItemIcon = NAV[n].icon || '📊';
        break;
      }
      if (NAV[n].children) {
        for (var c = 0; c < NAV[n].children.length; c++) {
          if (NAV[n].children[c].key === currentKey) {
            activeItemLabel = NAV[n].children[c].label;
            activeItemIcon = NAV[n].icon || '📱';
            break;
          }
        }
      }
    }

    var links = NAV.map(function (item) {
      // 1. Expandable menu item with sub-sidebar children
      if (item.children && item.children.length > 0) {
        var isChildActive = item.children.some(function (c) {
          return c.key === currentKey;
        });

        var savedExpand = null;
        try {
          savedExpand = sessionStorage.getItem('nav_expanded_' + item.key);
        } catch (e) {}

        var isExpanded = (savedExpand === '1') || (savedExpand === null && isChildActive);

        var childLinks = item.children.map(function (c) {
          var isSubActive = (c.key === currentKey);
          return (
            '<a class="nav-sub-item' + (isSubActive ? ' active' : '') + '" href="' + c.href + '" data-module-link="true">' +
              '<span class="sub-indicator">↳</span>' +
              '<span>' + escapeHtml(c.label) + '</span>' +
            '</a>'
          );
        }).join('');

        return (
          '<div class="nav-parent-wrapper">' +
            '<div class="nav-item nav-parent-item' + (isChildActive ? ' has-active-child' : '') + (isExpanded ? ' expanded' : '') + '" data-nav-group="' + item.key + '" role="button" tabindex="0">' +
              '<span class="nav-icon">' + item.icon + '</span>' +
              '<span class="nav-label">' + escapeHtml(item.label) + '</span>' +
              '<span class="nav-chevron">▼</span>' +
            '</div>' +
            '<div class="nav-sub-group ' + (isExpanded ? 'expanded' : 'collapsed') + '" id="sub-group-' + item.key + '">' +
              childLinks +
            '</div>' +
          '</div>'
        );
      }

      // 2. Standard single menu item
      var isSub = item.isSubItem;
      var styleAttr = isSub ? ' style="padding-left: 28px; font-size: 13px;"' : '';
      var subPrefix = isSub ? '<span style="margin-right: 6px; opacity: 0.65;">↳</span>' : '';
      var iconHtml = (!isSub && item.icon) ? '<span class="nav-icon">' + item.icon + '</span>' : '';
      return (
        '<a class="nav-item' + (item.key === currentKey ? ' active' : '') + (isSub ? ' nav-sub-item' : '') +
        '" href="' + item.href + '"' + styleAttr + ' data-module-link="true">' +
        iconHtml +
        '<span class="nav-label">' + subPrefix + escapeHtml(item.label) + '</span>' +
        '</a>'
      );
    }).join('');

    root.className = 'sidebar';
    root.innerHTML =
      '<div class="sidebar-brand">' +
        '<div class="brand-mark">IQ</div>' +
        '<div class="sidebar-brand-meta">' +
          '<div class="title">Admin Panel</div>' +
          '<div class="subtitle">' + escapeHtml(user.company_name || 'POS Management') + '</div>' +
        '</div>' +
        '<button class="sidebar-close-btn" id="sidebar-close-btn" type="button" aria-label="Close Navigation Sidebar">&times;</button>' +
      '</div>' +
      '<nav class="sidebar-nav">' + links + '</nav>' +
      '<div class="sidebar-footer">' +
        '<div class="session-card">' +
          '<div class="avatar">' + escapeHtml(initials(user.username)) + '</div>' +
          '<div class="meta">' +
            '<div class="name">' + escapeHtml(user.username) + '</div>' +
            '<div class="biz">Business ' + escapeHtml(user.business_id) + '</div>' +
          '</div>' +
        '</div>' +
        '<button class="logout-btn" id="logout-btn">Logout</button>' +
      '</div>';

    // Wire expandable sub-sidebar toggle interactions
    var parentItems = root.querySelectorAll('.nav-parent-item');
    for (var i = 0; i < parentItems.length; i++) {
      (function (el) {
        function toggle(e) {
          if (e) e.preventDefault();
          var groupKey = el.getAttribute('data-nav-group');
          var subGroup = document.getElementById('sub-group-' + groupKey);
          var willExpand = !el.classList.contains('expanded');

          el.classList.toggle('expanded', willExpand);
          if (subGroup) {
            subGroup.classList.toggle('expanded', willExpand);
            subGroup.classList.toggle('collapsed', !willExpand);
          }
          try {
            sessionStorage.setItem('nav_expanded_' + groupKey, willExpand ? '1' : '0');
          } catch (err) {}
        }

        el.addEventListener('click', toggle);
        el.addEventListener('keydown', function (e) {
          if (e.key === 'Enter' || e.key === ' ') {
            toggle(e);
          }
        });
      })(parentItems[i]);
    }

    document.getElementById('logout-btn').addEventListener('click', function () {
      Session.clear();
      location.replace('index.html');
    });

    // ── Common Header & Sidebar Drawer ───────────────────────
    var main = document.querySelector('.main');
    var commonHeader = document.getElementById('common-header');
    if (!commonHeader && main) {
      commonHeader = document.createElement('header');
      commonHeader.id = 'common-header';
      commonHeader.className = 'common-header';
      main.insertBefore(commonHeader, main.firstChild);
    }

    if (commonHeader) {
      commonHeader.innerHTML =
        '<div class="common-header-left">' +
          '<button class="common-sidebar-toggle" id="common-sidebar-toggle" type="button" aria-label="Toggle Sidebar" title="Toggle Sidebar">' +
            '<span class="toggle-icon">☰</span>' +
          '</button>' +
        '</div>' +
        '<div class="common-header-right">' +
          '<div class="common-user-card">' +
            '<div class="common-user-avatar" title="User Profile">' +
              '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' +
                '<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"></path>' +
                '<circle cx="12" cy="7" r="4"></circle>' +
              '</svg>' +
            '</div>' +
            '<div class="common-user-name">' + escapeHtml(user.username || 'Admin') + '</div>' +
          '</div>' +
        '</div>';
    }

    // Sidebar Backdrop Overlay
    var sidebarBackdrop = document.getElementById('sidebar-backdrop');
    if (!sidebarBackdrop) {
      sidebarBackdrop = document.createElement('div');
      sidebarBackdrop.id = 'sidebar-backdrop';
      sidebarBackdrop.className = 'sidebar-backdrop';
      document.body.appendChild(sidebarBackdrop);
    }

    function openSidebar() {
      if (root) root.classList.add('open');
      if (sidebarBackdrop) sidebarBackdrop.classList.add('open');
      document.body.classList.add('sidebar-mobile-open');
      document.body.style.overflow = 'hidden';
    }

    function closeSidebar() {
      if (root) root.classList.remove('open');
      if (sidebarBackdrop) sidebarBackdrop.classList.remove('open');
      document.body.classList.remove('sidebar-mobile-open');
      document.body.style.overflow = '';
    }

    function toggleSidebar(e) {
      if (e) e.stopPropagation();
      if (window.innerWidth <= 860) {
        if (root && root.classList.contains('open')) {
          closeSidebar();
        } else {
          openSidebar();
        }
      } else {
        var isCollapsed = document.body.classList.toggle('sidebar-collapsed');
        if (root) root.classList.toggle('collapsed', isCollapsed);
        try {
          localStorage.setItem('pos_sidebar_collapsed', isCollapsed ? '1' : '0');
        } catch (err) {}
      }
    }

    // Wire Header Click Events to Show Sidebar
    var toggleBtn = document.getElementById('common-sidebar-toggle');
    if (toggleBtn) {
      toggleBtn.onclick = toggleSidebar;
    }

    var sidebarCloseBtn = document.getElementById('sidebar-close-btn');
    if (sidebarCloseBtn) {
      sidebarCloseBtn.onclick = function (e) {
        e.preventDefault();
        closeSidebar();
      };
    }

    if (sidebarBackdrop) {
      sidebarBackdrop.onclick = function () {
        closeSidebar();
      };
    }

    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && root && root.classList.contains('open')) {
        closeSidebar();
      }
    });

    var commonLogoutBtn = document.getElementById('common-logout-btn');
    if (commonLogoutBtn) {
      commonLogoutBtn.onclick = function () {
        Session.clear();
        location.replace('index.html');
      };
    }

    // When clicking any module link in the sidebar on mobile, close the drawer
    var moduleLinks = root.querySelectorAll('a[data-module-link="true"]');
    for (var k = 0; k < moduleLinks.length; k++) {
      moduleLinks[k].addEventListener('click', function () {
        if (window.innerWidth <= 860) {
          closeSidebar();
        }
      });
    }

    // Restore desktop collapsed state if previously set
    try {
      if (window.innerWidth > 860 && localStorage.getItem('pos_sidebar_collapsed') === '1') {
        document.body.classList.add('sidebar-collapsed');
        if (root) root.classList.add('collapsed');
      }
    } catch (err) {}
  }

  /** Guard, then draw the shell. Returns the signed-in user, or null if redirecting. */
  function initPage(activeKey) {
    var user = guard();
    if (!user) return null;
    renderSidebar(activeKey, user);
    return user;
  }

  // ── Modal ─────────────────────────────────────────────

  function openModal(id) {
    var node = document.getElementById(id);
    if (node) node.classList.add('show');
  }

  function closeModal(id) {
    var node = document.getElementById(id);
    if (node) node.classList.remove('show');
  }

  /**
   * Wire a backdrop so clicking outside the dialog, or pressing Escape,
   * dismisses it — the same expectations any desktop dialog sets.
   */
  function bindModalDismiss(id, onClose) {
    var backdrop = document.getElementById(id);
    if (!backdrop) return;

    backdrop.addEventListener('mousedown', function (event) {
      if (event.target === backdrop) {
        closeModal(id);
        if (onClose) onClose();
      }
    });

    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && backdrop.classList.contains('show')) {
        closeModal(id);
        if (onClose) onClose();
      }
    });
  }

  /**
   * Promise-based confirmation dialog, built on demand and removed after use so
   * pages do not each have to carry their own confirm markup.
   */
  function confirmAction(options) {
    return new Promise(function (resolve) {
      var backdrop = document.createElement('div');
      backdrop.className = 'modal-backdrop show';
      backdrop.innerHTML =
        '<div class="modal" style="max-width:400px">' +
          '<div class="modal-head">' +
            '<h3>' + escapeHtml(options.title) + '</h3>' +
            '<button class="modal-close" data-act="cancel">&times;</button>' +
          '</div>' +
          '<div class="modal-body"><p>' + escapeHtml(options.message) + '</p></div>' +
          '<div class="modal-foot">' +
            '<button class="btn btn-secondary" data-act="cancel">Cancel</button>' +
            '<button class="btn ' + (options.danger ? 'btn-danger' : 'btn-primary') +
              '" data-act="confirm">' + escapeHtml(options.confirmLabel || 'Confirm') +
            '</button>' +
          '</div>' +
        '</div>';

      function settle(result) {
        document.removeEventListener('keydown', onKey);
        backdrop.remove();
        resolve(result);
      }

      function onKey(event) {
        if (event.key === 'Escape') settle(false);
      }

      backdrop.addEventListener('click', function (event) {
        var act = event.target.getAttribute('data-act');
        if (act === 'confirm') settle(true);
        else if (act === 'cancel' || event.target === backdrop) settle(false);
      });

      document.addEventListener('keydown', onKey);
      document.body.appendChild(backdrop);
      backdrop.querySelector('[data-act="confirm"]').focus();
    });
  }

  global.Portal.HOME = HOME;
  global.Portal.initPage = initPage;
  global.Portal.openModal = openModal;
  global.Portal.closeModal = closeModal;
  global.Portal.bindModalDismiss = bindModalDismiss;
  global.Portal.confirmAction = confirmAction;
})(window);
