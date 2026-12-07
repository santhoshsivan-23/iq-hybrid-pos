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
    { key: 'locations', label: 'Business Locations', href: 'locations.html', icon: '📍' },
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

  var SINGLE_ONLY_KEYS = {
    'business-details': true,
    'business-settings': true,
    'customer-settings': true,
    'tables': true,
    'smart-ordering': true,
    'smart-ordering-qr': true,
    'smart-ordering-config': true,
    'sales-commission': true,
  };

  function populateLocationSelectOptions(selectEl, allowAll) {
    if (!selectEl || !global.Portal.Location) return;
    var locs = global.Portal.Location.list();
    var currentVal = global.Portal.Location.getSelected();
    var html = '';

    if (allowAll && locs.length > 1) {
      html += '<option value="all">All Locations (' + locs.length + ')</option>';
    }
    for (var i = 0; i < locs.length; i++) {
      var l = locs[i];
      var label = l.name + (l.location_code ? ' (' + l.location_code + ')' : '');
      if (l.is_default) label += ' ★';
      if (l.status !== 'Active') label += ' [Inactive]';
      html += '<option value="' + escapeHtml(String(l.id)) + '">' + escapeHtml(label) + '</option>';
    }
    if (!html) {
      html = '<option value="">Main Location</option>';
    }
    selectEl.innerHTML = html;
    if (currentVal && Array.prototype.some.call(selectEl.options, function (o) { return o.value === currentVal; })) {
      selectEl.value = currentVal;
    } else if (selectEl.options.length > 0) {
      var fallbackVal = allowAll && locs.length > 1 ? 'all' : selectEl.options[0].value;
      if (locs.length === 1) fallbackVal = String(locs[0].id);
      selectEl.value = fallbackVal;
    }
  }

  function mountHeaderLocationSelector(activeKey) {
    if (!global.Portal.Location) return;
    var singleOnly = Boolean(SINGLE_ONLY_KEYS[activeKey]);
    global.Portal.Location.setSingleOnly(singleOnly);

    // Kick off locations load early so pickers and modals have data immediately
    var loadPromise = global.Portal.Location.load(false);

    if (activeKey === 'locations') return;

    var pageHead = document.querySelector('.main .page-head');
    if (!pageHead) return;

    var existingWrap = document.getElementById('portal-location-wrap');
    if (existingWrap) {
      populateLocationSelectOptions(document.getElementById('portal-location-select'), !singleOnly);
      return;
    }

    var wrap = document.createElement('div');
    wrap.id = 'portal-location-wrap';
    wrap.className = 'location-switcher-wrap';
    wrap.innerHTML =
      '<span class="location-switcher-icon" aria-hidden="true">📍</span>' +
      '<div class="location-switcher-inner">' +
        '<span class="location-switcher-lbl">' + (singleOnly ? 'Location' : 'Branch View') + '</span>' +
        '<select id="portal-location-select" class="location-switcher-select" aria-label="Select Business Location">' +
          '<option value="">Loading locations…</option>' +
        '</select>' +
      '</div>';

    var children = Array.prototype.slice.call(pageHead.children);
    var titleBlock = children[0];
    var rightSiblings = children.slice(1);

    var rightGroup = document.createElement('div');
    rightGroup.className = 'page-head-right';
    rightGroup.appendChild(wrap);
    for (var i = 0; i < rightSiblings.length; i++) {
      rightGroup.appendChild(rightSiblings[i]);
    }
    pageHead.appendChild(rightGroup);

    var selectEl = document.getElementById('portal-location-select');
    if (selectEl) {
      selectEl.addEventListener('change', function () {
        global.Portal.Location.setSelected(selectEl.value);
      });
    }

    var syncSelect = function () {
      populateLocationSelectOptions(document.getElementById('portal-location-select'), !singleOnly);
    };

    if (global.Portal.Location.list().length > 0) {
      syncSelect();
    }
    loadPromise.then(syncSelect);
    window.addEventListener('portal:locations-loaded', syncSelect);
    window.addEventListener('portal:locations-updated', syncSelect);
    window.addEventListener('portal:location-change', function (e) {
      var sel = document.getElementById('portal-location-select');
      if (sel && e.detail && e.detail.value && sel.value !== String(e.detail.value)) {
        if (Array.prototype.some.call(sel.options, function (o) { return o.value === String(e.detail.value); })) {
          sel.value = String(e.detail.value);
        }
      }
    });
  }

  /**
   * Reusable location selector inside CRUD popups/modals.
   * mode: 'multi' (checkbox list + Select All) | 'single' (dropdown)
   */
  var LocationPicker = {
    mount: function (containerOrId, opts) {
      opts = opts || {};
      var container = typeof containerOrId === 'string'
        ? document.getElementById(containerOrId)
        : containerOrId;
      if (!container) return null;

      var mode = opts.mode === 'single' ? 'single' : 'multi';
      var includeInactive = Boolean(opts.includeInactive);
      var labelText = opts.label || (mode === 'multi' ? 'Visible in Locations' : 'Location');
      var hintText = opts.hint || (mode === 'multi'
        ? 'Select one or more branches where this item is available.'
        : 'Select the specific branch for this resource.');
      var pickerId = opts.id || ('loc-picker-' + Math.random().toString(36).slice(2, 8));

      var state = {
        selectedIds: Array.isArray(opts.selectedIds)
          ? opts.selectedIds.map(Number).filter(function (n) { return n > 0; })
          : (opts.selectedId ? [Number(opts.selectedId)].filter(function (n) { return n > 0; }) : []),
      };

      function getFilteredLocs() {
        var all = global.Portal.Location ? global.Portal.Location.list() : [];
        return all.filter(function (l) {
          if (includeInactive) return true;
          return l.status === 'Active' || state.selectedIds.indexOf(Number(l.id)) !== -1;
        });
      }

      function ensureDefaultIfEmpty(locs) {
        if (state.selectedIds.length === 0 && !opts.allowEmpty && locs.length > 0) {
          var fallbackId = global.Portal.Location ? global.Portal.Location.resolveForWrite() : null;
          var match = locs.find(function (l) { return Number(l.id) === Number(fallbackId); }) || locs[0];
          if (match) state.selectedIds = [Number(match.id)];
        }
      }

      function emitChange() {
        if (typeof opts.onChange === 'function') {
          opts.onChange(mode === 'single' ? (state.selectedIds[0] || null) : state.selectedIds.slice());
        }
      }

      function render() {
        var locs = getFilteredLocs();
        ensureDefaultIfEmpty(locs);

        if (mode === 'single') {
          var optionsHtml = locs.map(function (l) {
            var lbl = l.name + (l.location_code ? ' (' + l.location_code + ')' : '');
            if (l.is_default) lbl += ' ★';
            if (l.status !== 'Active') lbl += ' [Inactive]';
            var sel = state.selectedIds.indexOf(Number(l.id)) !== -1 ? ' selected' : '';
            return '<option value="' + l.id + '"' + sel + '>' + escapeHtml(lbl) + '</option>';
          }).join('');
          container.innerHTML =
            '<div class="field loc-picker-field">' +
              '<label for="' + pickerId + '-select">' + escapeHtml(labelText) + '</label>' +
              '<select id="' + pickerId + '-select" class="loc-picker-select">' +
                (optionsHtml || '<option value="">No active locations found</option>') +
              '</select>' +
              (hintText ? '<span class="hint">' + escapeHtml(hintText) + '</span>' : '') +
            '</div>';
          var selEl = document.getElementById(pickerId + '-select');
          if (selEl) {
            selEl.addEventListener('change', function () {
              var n = parseInt(selEl.value, 10);
              state.selectedIds = n > 0 ? [n] : [];
              emitChange();
            });
          }
          return;
        }

        // Multi-select checkboxes with "Select All Locations (N)" toggle
        var allChecked = locs.length > 0 && locs.every(function (l) {
          return state.selectedIds.indexOf(Number(l.id)) !== -1;
        });
        var checkboxesHtml = locs.map(function (l) {
          var checked = state.selectedIds.indexOf(Number(l.id)) !== -1 ? ' checked' : '';
          return (
            '<label class="loc-picker-item">' +
              '<input type="checkbox" class="loc-picker-cb" value="' + l.id + '"' + checked + ' />' +
              '<span class="loc-picker-name">' + escapeHtml(l.name) + '</span>' +
              (l.location_code ? '<span class="loc-picker-code">' + escapeHtml(l.location_code) + '</span>' : '') +
              (l.is_default ? '<span class="loc-picker-tag">Default</span>' : '') +
              (l.status !== 'Active' ? '<span class="loc-picker-tag inactive">Inactive</span>' : '') +
            '</label>'
          );
        }).join('');

        container.innerHTML =
          '<div class="field loc-picker-field">' +
            '<div class="loc-picker-head">' +
              '<label>' + escapeHtml(labelText) + ' <span class="loc-picker-count">(' + state.selectedIds.length + '/' + locs.length + ')</span></label>' +
              (locs.length > 1
                ? '<label class="loc-picker-select-all">' +
                    '<input type="checkbox" id="' + pickerId + '-all"' + (allChecked ? ' checked' : '') + ' />' +
                    '<span>Select All Locations (' + locs.length + ')</span>' +
                  '</label>'
                : '') +
            '</div>' +
            '<div class="loc-picker-list">' +
              (checkboxesHtml || '<div class="hint" style="padding:8px;">No locations available.</div>') +
            '</div>' +
            (hintText ? '<span class="hint">' + escapeHtml(hintText) + '</span>' : '') +
          '</div>';

        var allCb = document.getElementById(pickerId + '-all');
        var itemCbs = container.querySelectorAll('.loc-picker-cb');
        var countSpan = container.querySelector('.loc-picker-count');

        function syncFromCheckboxes() {
          var next = [];
          for (var i = 0; i < itemCbs.length; i++) {
            if (itemCbs[i].checked) {
              next.push(parseInt(itemCbs[i].value, 10));
            }
          }
          state.selectedIds = next;
          if (countSpan) countSpan.textContent = '(' + next.length + '/' + locs.length + ')';
          if (allCb) allCb.checked = locs.length > 0 && next.length === locs.length;
          emitChange();
        }

        if (allCb) {
          allCb.addEventListener('change', function () {
            for (var i = 0; i < itemCbs.length; i++) {
              itemCbs[i].checked = allCb.checked;
            }
            syncFromCheckboxes();
          });
        }
        for (var j = 0; j < itemCbs.length; j++) {
          itemCbs[j].addEventListener('change', syncFromCheckboxes);
        }
      }

      render();
      if (global.Portal.Location) {
        global.Portal.Location.ready().then(function () {
          if (container.isConnected) render();
        });
      }

      return {
        getSelectedIds: function () {
          return state.selectedIds.slice();
        },
        getSelectedId: function () {
          return state.selectedIds[0] || null;
        },
        setSelectedIds: function (ids) {
          state.selectedIds = Array.isArray(ids)
            ? ids.map(Number).filter(function (n) { return n > 0; })
            : (ids ? [Number(ids)].filter(function (n) { return n > 0; }) : []);
          render();
        },
        validate: function () {
          if (state.selectedIds.length === 0) {
            return 'Please select at least one location.';
          }
          return null;
        },
        refresh: render,
      };
    },
  };

  function renderLocationBadges(item, maxVisible) {
    maxVisible = maxVisible || 2;
    var locs = [];
    if (Array.isArray(item)) {
      locs = item;
    } else if (item && Array.isArray(item.locations) && item.locations.length > 0) {
      locs = item.locations;
    } else if (item && Array.isArray(item.location_ids) && item.location_ids.length > 0 && global.Portal.Location) {
      locs = item.location_ids.map(function (id) {
        return global.Portal.Location.getById(id) || { id: id, name: 'Loc #' + id };
      });
    } else if (item && (item.location_name || item.location_id)) {
      var found = (!item.location_name && global.Portal.Location) ? global.Portal.Location.getById(item.location_id) : null;
      locs = [{ id: item.location_id, name: item.location_name || (found ? found.name : 'Loc #' + item.location_id), location_code: item.location_code || (found && found.location_code) }];
    }

    if (!locs.length) return '<span class="loc-badge muted">—</span>';

    var totalAvailable = global.Portal.Location ? global.Portal.Location.activeList().length : 0;
    if (totalAvailable > 1 && locs.length >= totalAvailable && locs.every(function (l) { return l.status !== 'Inactive'; })) {
      return '<span class="loc-badge loc-badge-all" title="' + escapeHtml(locs.map(function (l) { return l.name; }).join(', ')) + '">All Locations (' + locs.length + ')</span>';
    }

    var shown = locs.slice(0, maxVisible).map(function (l) {
      return '<span class="loc-badge">' + escapeHtml(l.name || l.location_code || ('#' + l.id)) + '</span>';
    }).join(' ');
    if (locs.length > maxVisible) {
      var extraTitle = locs.slice(maxVisible).map(function (l) { return l.name; }).join(', ');
      shown += ' <span class="loc-badge loc-badge-more" title="' + escapeHtml(extraTitle) + '">+' + (locs.length - maxVisible) + '</span>';
    }
    return '<div class="loc-badges-wrap">' + shown + '</div>';
  }

  /** Guard, then draw the shell. Returns the signed-in user, or null if redirecting. */
  function initPage(activeKey) {
    var user = guard();
    if (!user) return null;
    renderSidebar(activeKey, user);
    mountHeaderLocationSelector(activeKey);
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
  global.Portal.LocationPicker = LocationPicker;
  global.Portal.renderLocationBadges = renderLocationBadges;
  global.Portal.openModal = openModal;
  global.Portal.closeModal = closeModal;
  global.Portal.bindModalDismiss = bindModalDismiss;
  global.Portal.confirmAction = confirmAction;
})(window);
