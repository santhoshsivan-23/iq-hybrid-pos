/**
 * Customers & Smart Ordering Settings Management.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;

  var user = Portal.initPage('customers');
  if (!user) return;

  var customersState = {
    list: [],
    total: 0,
    page: 1,
    limit: 20,
    search: '',
  };

  var togglePasswordEl = document.getElementById('toggle-password-setting');
  var toggleDeliveryModuleEl = document.getElementById('toggle-delivery-module');
  var baseUrlInput = document.getElementById('input-base-url');
  var saveSettingsBtn = document.getElementById('btn-save-settings');
  var settingFeedback = document.getElementById('setting-feedback');
  var settingBadge = document.getElementById('setting-status-badge');
  var searchInput = document.getElementById('search');
  var tableHost = document.getElementById('table-host');

  function showSettingFeedback(msg, isError) {
    settingFeedback.className = 'setting-alert ' + (isError ? 'error' : 'success');
    settingFeedback.textContent = msg;
    settingFeedback.style.display = 'block';
    setTimeout(function () {
      settingFeedback.style.display = 'none';
    }, 4000);
  }

  function updateSettingBadge(isPasswordRequired) {
    if (isPasswordRequired) {
      settingBadge.className = 'badge badge-primary';
      settingBadge.textContent = 'Password Required';
    } else {
      settingBadge.className = 'badge badge-sub';
      settingBadge.textContent = 'Phone Only';
    }
  }

  // ── Load Settings ─────────────────────────────────────
  function loadSettings() {
    Api.get('/api/settings')
      .then(function (res) {
        var settings = res.settings || {};
        var isPassReq = settings.register_with_password === 'true' || settings.register_with_password === '1';
        var isDeliveryEnabled = settings.enable_delivery_module === 'true' || settings.enable_delivery_module === '1';
        togglePasswordEl.checked = isPassReq;
        toggleDeliveryModuleEl.checked = isDeliveryEnabled;
        baseUrlInput.value = settings.smart_ordering_base_url || 'http://localhost:5173';
        updateSettingBadge(isPassReq);
      })
      .catch(function (err) {
        console.error('Failed to load settings:', err);
      });
  }

  function saveSettings() {
    saveSettingsBtn.disabled = true;
    var isPassReq = togglePasswordEl.checked ? 'true' : 'false';
    var isDeliveryEnabled = toggleDeliveryModuleEl.checked ? 'true' : 'false';
    var baseUrl = (baseUrlInput.value || '').trim() || 'http://localhost:5173';

    Promise.all([
      Api.post('/api/settings', { setting_key: 'register_with_password', setting_value: isPassReq }),
      Api.post('/api/settings', { setting_key: 'smart_ordering_base_url', setting_value: baseUrl }),
      Api.post('/api/settings', { setting_key: 'enable_delivery_module', setting_value: isDeliveryEnabled }),
    ])
      .then(function () {
        saveSettingsBtn.disabled = false;
        updateSettingBadge(togglePasswordEl.checked);
        showSettingFeedback('Settings saved successfully! Smart ordering authentication updated.', false);
      })
      .catch(function (err) {
        saveSettingsBtn.disabled = false;
        showSettingFeedback(err.message || 'Failed to save settings.', true);
      });
  }

  togglePasswordEl.addEventListener('change', function () {
    updateSettingBadge(togglePasswordEl.checked);
    saveSettings();
  });

  toggleDeliveryModuleEl.addEventListener('change', function () {
    saveSettings();
  });

  saveSettingsBtn.addEventListener('click', function () {
    saveSettings();
  });

  // ── Load Customers ────────────────────────────────────
  function loadCustomers() {
    tableHost.innerHTML = '<div class="empty-state">Loading customers…</div>';

    var url = '/api/customers/all?page=' + customersState.page + '&limit=' + customersState.limit;
    if (customersState.search) {
      url += '&search=' + encodeURIComponent(customersState.search);
    }

    Api.get(url)
      .then(function (payload) {
        customersState.list = payload.customers || [];
        customersState.total = (payload.pagination && payload.pagination.total) || customersState.list.length;
        renderCustomers();
        updateStats();
      })
      .catch(function (err) {
        tableHost.innerHTML = '<div class="empty-state error">' + escapeHtml(err.message || 'Failed to load customers.') + '</div>';
      });
  }

  function updateStats() {
    var withPass = 0;
    var phoneOnly = 0;
    customersState.list.forEach(function (c) {
      if (c.has_password) withPass++;
      else phoneOnly++;
    });

    document.getElementById('stat-total').textContent = customersState.total;
    document.getElementById('stat-password').textContent = withPass;
    document.getElementById('stat-phone-only').textContent = phoneOnly;
  }

  function renderCustomers() {
    if (customersState.list.length === 0) {
      tableHost.innerHTML =
        '<div class="empty-state">' +
          '<div style="font-size:28px;margin-bottom:8px;">👥</div>' +
          '<strong>No customers found</strong>' +
          '<p style="color:var(--text-med);font-size:13px;margin-top:4px;">' +
            (customersState.search ? 'Try adjusting your search filter.' : 'Customers who register or sign in via Smart Ordering will appear here.') +
          '</p>' +
        '</div>';
      return;
    }

    var rows = customersState.list.map(function (c) {
      var dateStr = c.created_at ? new Date(c.created_at).toLocaleDateString(undefined, {
        year: 'numeric',
        month: 'short',
        day: 'numeric',
        hour: '2-digit',
        minute: '2-digit'
      }) : '—';

      var securityBadge = c.has_password
        ? '<span class="badge badge-primary">Password Set</span>'
        : '<span class="badge badge-sub">Phone Verified</span>';

      return (
        '<tr>' +
          '<td><strong>#' + escapeHtml(String(c.id)) + '</strong></td>' +
          '<td><strong style="color:var(--text);">' + escapeHtml(c.name) + '</strong></td>' +
          '<td>' + escapeHtml(c.phone) + '</td>' +
          '<td>' + securityBadge + '</td>' +
          '<td><span style="color:var(--text-med);font-size:12px;">' + escapeHtml(dateStr) + '</span></td>' +
          '<td>' +
            '<button class="btn btn-danger btn-sm" data-action="delete" data-id="' + c.id + '" data-name="' + escapeHtml(c.name) + '">' +
              'Delete' +
            '</button>' +
          '</td>' +
        '</tr>'
      );
    }).join('');

    tableHost.innerHTML =
      '<table class="table">' +
        '<thead>' +
          '<tr>' +
            '<th>ID</th>' +
            '<th>Customer Name</th>' +
            '<th>Phone Number</th>' +
            '<th>Security</th>' +
            '<th>Registered Date</th>' +
            '<th>Actions</th>' +
          '</tr>' +
        '</thead>' +
        '<tbody>' + rows + '</tbody>' +
      '</table>';

    tableHost.querySelectorAll('[data-action="delete"]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = btn.getAttribute('data-id');
        var name = btn.getAttribute('data-name');
        handleDeleteCustomer(id, name);
      });
    });
  }

  function handleDeleteCustomer(id, name) {
    Portal.confirm({
      title: 'Delete Customer',
      message: 'Are you sure you want to delete customer "' + name + '" (ID #' + id + ')? This cannot be undone.',
      confirmText: 'Delete Customer',
      isDanger: true,
      onConfirm: function () {
        return Api.delete('/api/customers/' + id)
          .then(function () {
            loadCustomers();
          })
          .catch(function (err) {
            alert('Failed to delete customer: ' + (err.message || 'Unknown error'));
          });
      }
    });
  }

  // ── Search Listener ───────────────────────────────────
  var searchDebounce = null;
  searchInput.addEventListener('input', function () {
    clearTimeout(searchDebounce);
    searchDebounce = setTimeout(function () {
      customersState.search = (searchInput.value || '').trim();
      customersState.page = 1;
      loadCustomers();
    }, 300);
  });

  // Initial load
  loadSettings();
  loadCustomers();
})();
