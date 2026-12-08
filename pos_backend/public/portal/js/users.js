/**
 * Users page.
 *
 * Lists every account under the business. The owner's Admin row is shown for
 * context but its actions are disabled — it is the account that grants access
 * to this page, and the API refuses to change it here regardless.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var formatDate = Portal.formatDate;
  var toast = Portal.toast;

  var currentUser = Portal.initPage('users');
  if (!currentUser) return;

  var usersState = {
    page: 1,
    limit: 20,
    search: '',
    total: 0,
    totalPages: 1,
  };

  var users = [];
  var availableGroups = [];
  var selectedGroupIds = new Set();
  var editingId = null;
  var locationPicker = null;

  var tableHost = document.getElementById('table-host');
  var paginationHost = document.getElementById('pagination-host');
  var searchInput = document.getElementById('search');
  var modalAlert = document.getElementById('modal-alert');
  var passwordInput = document.getElementById('password');
  var passwordHint = document.getElementById('password-hint');
  var commissionModeSelect = document.getElementById('commission_mode');
  var userCommWrap = document.getElementById('user-commission-wrap');
  var commModeNote = document.getElementById('commission-mode-note');
  var groupsHeading = document.getElementById('commission-groups-heading');
  var groupsSearchInput = document.getElementById('commission-groups-search');
  var groupsListEl = document.getElementById('commission-groups-list');
  var saveBtn = document.getElementById('modal-save');
  var searchDebounce = null;

  // ── Rendering ─────────────────────────────────────────

  function statusBadge(status) {
    var cls = status === 'Active' ? 'badge-active' : 'badge-inactive';
    return '<span class="badge ' + cls + '"><span class="dot"></span>' + status + '</span>';
  }

  function roleBadge(role) {
    return role === 'Admin'
      ? '<span class="badge badge-admin">Admin</span>'
      : '<span class="badge badge-staff">Staff</span>';
  }

  function renderStats(stats) {
    if (stats) {
      document.getElementById('stat-total').textContent = stats.total || 0;
      document.getElementById('stat-active').textContent = stats.active || 0;
      document.getElementById('stat-inactive').textContent = stats.inactive || 0;
    }
  }

  function renderRow(user) {
    // The owner account is read-only here; so is your own row, since locking
    // yourself out mid-session is never the intent.
    var isAdmin = user.role === 'Admin';
    var isSelf = user.id === currentUser.id;
    var locked = isAdmin || isSelf;
    var lockReason = isAdmin
      ? 'The administrator account is managed from the Account screen'
      : 'You cannot change your own account here';

    var toggleLabel = user.status === 'Active' ? 'Deactivate' : 'Activate';
    var disabled = locked ? ' disabled title="' + lockReason + '"' : '';

    var mode = user.commission_mode || (user.sales_commission_percentage != null ? 'user' : 'none');
    var modeBadgeClass = mode === 'both' || mode === 'user' ? 'badge-active' : (mode === 'business' ? 'badge-primary' : 'badge-inactive');
    var modeLabel = mode === 'both' ? 'Both' : (mode === 'user' ? 'User' : (mode === 'business' ? 'Business' : 'None'));
    var pctHtml = (mode === 'user' || mode === 'both') && user.sales_commission_percentage != null
      ? ' <strong>' + Number(user.sales_commission_percentage).toFixed(2) + '%</strong>'
      : '';
    var uGroups = Array.isArray(user.commission_groups) ? user.commission_groups : [];
    var groupsHtml = uGroups.length > 0
      ? '<div class="cell-sub">Groups: ' +
          uGroups.slice(0, 2).map(function (g) { return escapeHtml(g.name); }).join(', ') +
          (uGroups.length > 2 ? ' +' + (uGroups.length - 2) : '') +
        '</div>'
      : '';

    var locBadgesHtml = isAdmin
      ? '<span class="loc-badge">All Locations</span>'
      : Portal.renderLocationBadges(user, 2);

    return (
      '<tr>' +
        '<td>' +
          '<div class="cell-strong">' + escapeHtml(user.username) + '</div>' +
          (isSelf ? '<div class="cell-sub">That’s you</div>' : '') +
        '</td>' +
        '<td>' + locBadgesHtml + '</td>' +
        '<td>' + escapeHtml(user.email) + '</td>' +
        '<td>' + roleBadge(user.role) + '</td>' +
        '<td><span class="badge ' + modeBadgeClass + '">' + modeLabel + '</span>' + pctHtml + groupsHtml + '</td>' +
        '<td>' + statusBadge(user.status) + '</td>' +
        '<td>' + formatDate(user.created_at) + '</td>' +
        '<td class="actions-col"><div class="row-actions">' +
          '<button class="btn-link edit" data-act="edit" data-id="' + user.id + '"' +
            (isAdmin ? ' disabled title="' + lockReason + '"' : '') + '>Edit</button>' +
          '<button class="btn-link" data-act="toggle" data-id="' + user.id + '"' +
            disabled + '>' + toggleLabel + '</button>' +
          '<button class="btn-link danger" data-act="delete" data-id="' + user.id + '"' +
            disabled + '>Delete</button>' +
        '</div></td>' +
      '</tr>'
    );
  }

  function renderTable() {
    if (usersState.total === 0 && !usersState.search) {
      tableHost.innerHTML =
        '<div class="state"><h4>No users yet</h4><p>Add accounts for the waiters and cashiers who ' +
        'will sign in to the POS applications.</p>' +
        '<button class="btn btn-primary" id="empty-add">+ Add User</button></div>';
      document.getElementById('empty-add').addEventListener('click', openCreate);
      paginationHost.innerHTML = '';
      return;
    }

    if (users.length === 0) {
      tableHost.innerHTML =
        '<div class="state"><h4>No matches</h4>' +
        '<p>No username or email matches "' + escapeHtml(usersState.search) + '".</p></div>';
      paginationHost.innerHTML = '';
      return;
    }

    tableHost.innerHTML =
      '<div class="table-wrap"><table>' +
        '<thead><tr>' +
          '<th>Username</th><th>Locations</th><th>Email</th><th>Role</th><th>Commission</th>' +
          '<th>Status</th><th>Created</th><th class="actions-col">Actions</th>' +
        '</tr></thead>' +
        '<tbody>' + users.map(renderRow).join('') + '</tbody>' +
      '</table></div>';

    renderPagination();
  }

  function renderPagination() {
    var total = usersState.total;
    var page = usersState.page;
    var limit = usersState.limit;
    var totalPages = usersState.totalPages;

    if (totalPages <= 1) { paginationHost.innerHTML = ''; return; }

    var from = (page - 1) * limit + 1;
    var to = Math.min(page * limit, total);

    var btns = '<button class="pagination-btn" data-page="' + (page - 1) + '"' +
      (page <= 1 ? ' disabled' : '') + '>&#8592; Prev</button>';

    pageWindow(page, totalPages).forEach(function (p, idx, arr) {
      if (idx > 0 && p - arr[idx - 1] > 1) btns += '<span class="pagination-ellipsis">…</span>';
      btns += '<button class="pagination-btn' + (p === page ? ' active' : '') + '" data-page="' + p + '">' + p + '</button>';
    });

    btns += '<button class="pagination-btn" data-page="' + (page + 1) + '"' +
      (page >= totalPages ? ' disabled' : '') + '>Next &#8594;</button>';

    paginationHost.innerHTML =
      '<div class="pagination-wrap">' +
        '<span class="pagination-info">Showing ' + from + '–' + to + ' of ' + total + ' users</span>' +
        '<div class="pagination-controls">' + btns + '</div>' +
      '</div>';

    paginationHost.querySelectorAll('[data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        if (btn.disabled) return;
        var p = parseInt(btn.getAttribute('data-page'), 10);
        if (p < 1 || p > totalPages) return;
        usersState.page = p;
        load();
      });
    });
  }

  function pageWindow(current, total) {
    var pages = [];
    for (var p = 1; p <= total; p++) {
      if (p === 1 || p === total || (p >= current - 2 && p <= current + 2)) pages.push(p);
    }
    return pages;
  }

  function showLoading() {
    tableHost.innerHTML =
      '<div class="state"><div class="spinner"></div><p>Loading users…</p></div>';
  }

  // ── Data ──────────────────────────────────────────────

  function loadGroups() {
    return Api.get('/api/sales-commission/groups', { locationId: 'all' })
      .then(function (payload) {
        availableGroups = (payload && payload.groups) || [];
      })
      .catch(function () {
        availableGroups = [];
      });
  }

  function groupMatchesSelectedUserLocations(group) {
    if (!locationPicker) return true;
    var locIds = locationPicker.getSelectedIds();
    if (!locIds || locIds.length === 0) return true;
    var locSet = new Set(locIds.map(Number));
    if (Array.isArray(group.location_ids) && group.location_ids.length > 0) {
      return group.location_ids.some(function (id) { return locSet.has(Number(id)); });
    }
    if (group.location_id != null) {
      return locSet.has(Number(group.location_id));
    }
    return true;
  }

  function renderCommissionGroupsPicker() {
    groupsHeading.textContent = 'Commission Group (' + selectedGroupIds.size + ' selected)';
    var q = (groupsSearchInput.value || '').trim().toLowerCase();
    var filtered = availableGroups.filter(function (g) {
      if (!groupMatchesSelectedUserLocations(g)) return false;
      return !q || (g.name || '').toLowerCase().indexOf(q) !== -1;
    });

    if (filtered.length === 0) {
      groupsListEl.innerHTML =
        '<div style="padding:12px;text-align:center;color:var(--text-med);font-size:12.5px;">' +
          'No Commission Groups available.' +
        '</div>';
      return;
    }

    groupsListEl.innerHTML = filtered.map(function (g) {
      var checked = selectedGroupIds.has(g.id);
      var rateText = g.commission_type === 'Percentage'
        ? Number(g.commission_value || 0).toFixed(2) + '%'
        : Number(g.commission_value || 0).toFixed(2) + '/unit';
      return (
        '<label style="display:flex;align-items:center;justify-content:space-between;gap:8px;padding:7px 8px;border-radius:6px;cursor:pointer;font-size:13px;background:' + (checked ? '#eff6ff' : 'transparent') + ';">' +
          '<span style="display:flex;align-items:center;gap:8px;">' +
            '<input type="checkbox" data-gid="' + g.id + '"' + (checked ? ' checked' : '') + ' />' +
            '<span style="font-weight:' + (checked ? '600' : '500') + ';color:var(--text);">' + escapeHtml(g.name) + '</span>' +
          '</span>' +
          '<span style="font-size:11.5px;color:var(--text-med);">' + escapeHtml(g.target_type) + ' · ' + rateText + '</span>' +
        '</label>'
      );
    }).join('');
  }

  function syncCommissionUI() {
    var mode = commissionModeSelect.value || 'business';
    var allowsUser = mode === 'user' || mode === 'both';
    userCommWrap.style.display = allowsUser ? 'block' : 'none';
    commModeNote.style.display = allowsUser ? 'none' : 'block';
    if (!allowsUser) {
      commModeNote.textContent = mode === 'business'
        ? 'This user receives Business Sales Commission Configuration only.'
        : 'Sales commission is disabled for this user.';
    } else {
      renderCommissionGroupsPicker();
    }
  }

  function load() {
    tableHost.innerHTML = '<div class="state"><div class="spinner"></div><p>Loading users…</p></div>';
    paginationHost.innerHTML = '';
    var url = '/api/users?page=' + usersState.page + '&limit=' + usersState.limit;
    if (usersState.search) url += '&search=' + encodeURIComponent(usersState.search);
    return Api.get(url)
      .then(function (payload) {
        users = payload.users || [];
        var pagination = payload.pagination || {};
        usersState.total = pagination.total || 0;
        usersState.totalPages = pagination.totalPages || 1;
        renderStats(payload.stats || {});
        renderTable();
      })
      .catch(function (error) {
        tableHost.innerHTML =
          '<div class="state"><h4>Could not load users</h4><p>' + escapeHtml(error.message) + '</p></div>';
      });
  }

  // ── Modal ─────────────────────────────────────────────

  function clearModalAlert() {
    modalAlert.className = 'alert';
  }

  function showModalError(message) {
    modalAlert.textContent = message;
    modalAlert.className = 'alert alert-error show';
  }

  function mountLocationPicker(selectedIds) {
    locationPicker = Portal.LocationPicker.mount('user-location-picker', {
      mode: 'multi',
      selectedIds: selectedIds,
      label: 'Assigned Locations *',
      hint: 'Select every location where this staff user can sign in and access orders.',
      onChange: function () {
        renderCommissionGroupsPicker();
      },
    });
  }

  function openCreate() {
    editingId = null;
    clearModalAlert();
    document.getElementById('modal-title').textContent = 'Add User';
    document.getElementById('username').value = '';
    document.getElementById('email').value = '';
    passwordInput.value = '';
    passwordInput.placeholder = 'At least 8 characters';
    passwordHint.textContent =
      'Minimum 8 characters, with at least one letter and one number.';
    document.getElementById('status').value = 'Active';
    var defLoc = Portal.Location.resolveForWrite();
    mountLocationPicker(defLoc ? [defLoc] : undefined);
    commissionModeSelect.value = 'business';
    document.getElementById('sales_commission_percentage').value = '';
    selectedGroupIds = new Set();
    groupsSearchInput.value = '';
    syncCommissionUI();
    Portal.openModal('user-modal');
    document.getElementById('username').focus();
  }

  function openEdit(user) {
    editingId = user.id;
    clearModalAlert();
    document.getElementById('modal-title').textContent = 'Edit User';
    document.getElementById('username').value = user.username;
    document.getElementById('email').value = user.email;
    passwordInput.value = '';
    passwordInput.placeholder = 'Leave blank to keep current password';
    passwordHint.textContent =
      'Leave blank to keep the current password, or type a new one to reset it.';
    document.getElementById('status').value = user.status;
    var locIds = Array.isArray(user.location_ids) && user.location_ids.length > 0
      ? user.location_ids
      : (user.location_id ? [user.location_id] : undefined);
    mountLocationPicker(locIds);
    commissionModeSelect.value = user.commission_mode || (user.sales_commission_percentage != null ? 'user' : 'business');
    document.getElementById('sales_commission_percentage').value =
      user.sales_commission_percentage != null ? String(user.sales_commission_percentage) : '';
    selectedGroupIds = new Set(Array.isArray(user.commission_group_ids) ? user.commission_group_ids : []);
    groupsSearchInput.value = '';
    syncCommissionUI();
    Portal.openModal('user-modal');
    document.getElementById('username').focus();
  }

  function submitForm(event) {
    event.preventDefault();
    clearModalAlert();

    var password = passwordInput.value;
    var mode = commissionModeSelect.value || 'business';
    var allowsUserRules = mode === 'user' || mode === 'both';
    var rawCommission = document.getElementById('sales_commission_percentage').value.trim();
    var parsedCommission = null;
    if (allowsUserRules && rawCommission !== '') {
      var numComm = Number(rawCommission);
      if (!Number.isFinite(numComm) || numComm < 0 || numComm > 100) {
        return showModalError('Sales commission percentage must be between 0 and 100.');
      }
      parsedCommission = Math.round(numComm * 100) / 100;
    }

    var locErr = locationPicker ? locationPicker.validate() : null;
    if (locErr) return showModalError(locErr);

    var selectedLocationIds = locationPicker
      ? locationPicker.getSelectedIds()
      : [];
    if (selectedLocationIds.length === 0) {
      var fallbackLoc = Portal.Location.resolveForWrite();
      if (fallbackLoc) selectedLocationIds = [fallbackLoc];
    }

    var body = {
      username: document.getElementById('username').value.trim(),
      email: document.getElementById('email').value.trim(),
      status: document.getElementById('status').value,
      location_ids: selectedLocationIds,
      location_id: selectedLocationIds[0],
      commission_mode: mode,
      sales_commission_percentage: allowsUserRules ? parsedCommission : null,
      commission_group_ids: allowsUserRules ? Array.from(selectedGroupIds) : [],
    };

    if (!body.username) return showModalError('Username is required.');
    if (!body.email) return showModalError('Email address is required.');

    if (editingId) {
      // Blank means "leave the password alone", so it is only sent when filled.
      if (password) body.password = password;
    } else {
      if (!password) return showModalError('Password is required for a new user.');
      body.password = password;
    }

    saveBtn.disabled = true;
    saveBtn.textContent = 'Saving…';

    var reqOpts = selectedLocationIds.length > 1
      ? { locationId: 'all' }
      : (selectedLocationIds[0] ? { locationId: selectedLocationIds[0] } : undefined);
    var call = editingId
      ? Api.put('/api/users/' + editingId, body, reqOpts)
      : Api.post('/api/users', body, reqOpts);

    call
      .then(function (payload) {
        Portal.closeModal('user-modal');
        toast(payload.message);
        return load();
      })
      .catch(function (error) {
        showModalError(error.message);
      })
      .finally(function () {
        saveBtn.disabled = false;
        saveBtn.textContent = 'Save User';
      });
  }

  // ── Row actions ───────────────────────────────────────

  function toggleStatus(user) {
    var next = user.status === 'Active' ? 'Inactive' : 'Active';

    Portal.confirmAction({
      title: next === 'Active' ? 'Activate user' : 'Deactivate user',
      message:
        next === 'Active'
          ? '“' + user.username + '” will be able to sign in to the POS applications again.'
          : '“' + user.username + '” will be blocked from signing in to the Desktop POS ' +
            'and Mobile POS until reactivated. The account and its credentials are kept.',
      confirmLabel: next === 'Active' ? 'Activate' : 'Deactivate',
      danger: next === 'Inactive',
    }).then(function (confirmed) {
      if (!confirmed) return;

      var uLocId = user.location_id || (Array.isArray(user.location_ids) && user.location_ids[0]);
      Api.patch(
        '/api/users/' + user.id + '/status',
        { status: next },
        uLocId ? { locationId: uLocId } : undefined
      )
        .then(function (payload) {
          toast(payload.message);
          return load();
        })
        .catch(function (error) {
          toast(error.message, 'error');
        });
    });
  }

  function removeUser(user) {
    Portal.confirmAction({
      title: 'Delete user',
      message:
        'Delete “' + user.username + '”? This cannot be undone. Deactivate the account ' +
        'instead if the person may return.',
      confirmLabel: 'Delete',
      danger: true,
    }).then(function (confirmed) {
      if (!confirmed) return;

      var uLocId = user.location_id || (Array.isArray(user.location_ids) && user.location_ids[0]);
      Api.del('/api/users/' + user.id, uLocId ? { locationId: uLocId } : undefined)
        .then(function (payload) {
          toast(payload.message);
          return load();
        })
        .catch(function (error) {
          toast(error.message, 'error');
        });
    });
  }

  // ── Wiring ────────────────────────────────────────────

  tableHost.addEventListener('click', function (event) {
    var button = event.target.closest('[data-act]');
    if (!button || button.disabled) return;

    var id = Number(button.getAttribute('data-id'));
    var user = users.find(function (item) { return item.id === id; });
    if (!user) return;

    var act = button.getAttribute('data-act');
    if (act === 'edit') openEdit(user);
    else if (act === 'toggle') toggleStatus(user);
    else if (act === 'delete') removeUser(user);
  });

  document.getElementById('add-btn').addEventListener('click', openCreate);
  document.getElementById('modal-close').addEventListener('click', function () {
    Portal.closeModal('user-modal');
  });
  document.getElementById('modal-cancel').addEventListener('click', function () {
    Portal.closeModal('user-modal');
  });
  document.getElementById('user-form').addEventListener('submit', submitForm);
  searchInput.addEventListener('input', function () {
    clearTimeout(searchDebounce);
    var term = searchInput.value.trim();
    searchDebounce = setTimeout(function () {
      usersState.search = term;
      usersState.page = 1;
      load();
    }, 300);
  });
  commissionModeSelect.addEventListener('change', syncCommissionUI);
  groupsSearchInput.addEventListener('input', renderCommissionGroupsPicker);
  groupsListEl.addEventListener('change', function (event) {
    var gid = parseInt(event.target.getAttribute('data-gid'), 10);
    if (isNaN(gid)) return;
    if (event.target.checked) selectedGroupIds.add(gid);
    else selectedGroupIds.delete(gid);
    renderCommissionGroupsPicker();
  });
  Portal.bindModalDismiss('user-modal');
  window.addEventListener('portal:location-change', function () {
    usersState.page = 1;
    loadGroups();
    load();
  });

  Portal.Location.ready().then(function () {
    loadGroups();
    load();
  });
})();
