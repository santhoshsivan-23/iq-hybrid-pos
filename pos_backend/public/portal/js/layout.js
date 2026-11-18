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
    { key: 'dashboard', label: 'Dashboard', href: 'dashboard.html' },
    { key: 'sales', label: 'Sales', href: 'sales.html' },
    { key: 'analytics', label: 'Analytics Dashboard', href: 'analytics.html' },
    { key: 'business-settings', label: 'Business Settings', href: 'business-settings.html' },
    { key: 'tables', label: 'Tables & QR Codes', href: 'tables.html' },
    { key: 'smart-ordering', label: 'Smart Ordering', href: 'smart-ordering.html' },
    { key: 'customers', label: 'Customers', href: 'customers.html' },
    { key: 'customer-credits', label: 'View Credits', href: 'customer-credits.html', isSubItem: true },
    { key: 'coupons', label: 'Coupon Management', href: 'coupons.html' },
    { key: 'categories', label: 'Category Management', href: 'categories.html' },
    { key: 'products', label: 'Product Inventory', href: 'products.html' },
    { key: 'printer-groups', label: 'Printer Groups', href: 'printer-groups.html' },
    { key: 'terminals', label: 'Terminal Management', href: 'terminals.html' },
    { key: 'users', label: 'Users', href: 'users.html' },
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

    var links = NAV.map(function (item) {
      var isSub = item.isSubItem;
      var styleAttr = isSub ? ' style="padding-left: 28px; font-size: 13px;"' : '';
      var subPrefix = isSub ? '<span style="margin-right: 6px; opacity: 0.65;">↳</span>' : '';
      return (
        '<a class="nav-item' + (item.key === activeKey ? ' active' : '') + (isSub ? ' nav-sub-item' : '') +
        '" href="' + item.href + '"' + styleAttr + '>' +
        '<span>' + subPrefix + escapeHtml(item.label) + '</span>' +
        '</a>'
      );
    }).join('');

    root.className = 'sidebar';
    root.innerHTML =
      '<div class="sidebar-brand">' +
        '<div class="brand-mark">IQ</div>' +
        '<div>' +
          '<div class="title">Admin Panel</div>' +
          '<div class="subtitle">' + escapeHtml(user.company_name || 'POS Management') + '</div>' +
        '</div>' +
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

    document.getElementById('logout-btn').addEventListener('click', function () {
      Session.clear();
      location.replace('index.html');
    });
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
