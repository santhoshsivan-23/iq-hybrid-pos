/* Payment Methods Management */
(function () {
  'use strict';

  // Guard: redirect to login if not an Admin, draw sidebar.
  if (!Portal.initPage('payments')) return;

  var escapeHtml = Portal.escapeHtml;
  var toast      = Portal.toast;

  var API_BASE = '/api/payment-methods';

  /** Attach the session Bearer token to mutating requests. */
  function authHeaders() {
    var token = Portal.Session.token();
    var h = { 'Content-Type': 'application/json' };
    if (token) h.Authorization = 'Bearer ' + token;
    return h;
  }

  var paymentMethods = [];

  var tbody        = document.getElementById('payments-tbody');
  var statTotal    = document.getElementById('stat-total');
  var statPos      = document.getElementById('stat-pos');
  var statSmart    = document.getElementById('stat-smart');
  var statDisabled = document.getElementById('stat-disabled');

  var modalTitle   = document.getElementById('payment-modal-title');
  var fieldId      = document.getElementById('field-id');
  var fieldName    = document.getElementById('field-name');
  var fieldCode    = document.getElementById('field-code');
  var fieldOrder   = document.getElementById('field-order');
  var fieldEnabled = document.getElementById('field-enabled');
  var cashNote     = document.getElementById('permanent-cash-note');
  var formError    = document.getElementById('payment-form-error');

  var btnAdd          = document.getElementById('btn-add-payment');
  var btnCloseModal   = document.getElementById('btn-close-modal');
  var btnCancelModal  = document.getElementById('btn-cancel-modal');
  var btnSave         = document.getElementById('btn-save-payment');

  function isPermanentCash(m) {
    if (!m) return false;
    return Number(m.is_permanent) === 1 ||
      String(m.code || '').trim().toLowerCase() === 'cash' ||
      String(m.name || '').trim().toLowerCase() === 'cash';
  }

  function normalizeAvailableIn(val) {
    if (val === 'POS' || val === 'Smart Ordering' || val === 'Both') return val;
    return 'Both';
  }

  function getSelectedAvailableIn() {
    var checked = document.querySelector('input[name="available_in"]:checked');
    return checked ? normalizeAvailableIn(checked.value) : 'Both';
  }

  function setSelectedAvailableIn(val) {
    var target = normalizeAvailableIn(val);
    var radios = document.querySelectorAll('input[name="available_in"]');
    for (var i = 0; i < radios.length; i++) {
      radios[i].checked = radios[i].value === target;
    }
  }

  // ── Data ──────────────────────────────────────────────

  function loadPaymentMethods() {
    tbody.innerHTML = '<tr><td colspan="7" class="table-empty">Loading payment types…</td></tr>';
    return fetch(API_BASE)
      .then(function (res) { return res.json(); })
      .then(function (data) {
        if (data.success && Array.isArray(data.payment_methods)) {
          paymentMethods = data.payment_methods;
          renderTable();
          updateStats();
        } else {
          tbody.innerHTML = '<tr><td colspan="7" class="table-empty">Failed to load payment types.</td></tr>';
        }
      })
      .catch(function (err) {
        console.error(err);
        tbody.innerHTML = '<tr><td colspan="7" class="table-empty">Network error loading payment types.</td></tr>';
      });
  }

  function updateStats() {
    var total = paymentMethods.length;
    var enabledList = paymentMethods.filter(function (m) { return Number(m.is_enabled) === 1; });
    var posEnabled = enabledList.filter(function (m) {
      var ch = normalizeAvailableIn(m.available_in);
      return ch === 'POS' || ch === 'Both';
    }).length;
    var smartEnabled = enabledList.filter(function (m) {
      var ch = normalizeAvailableIn(m.available_in);
      return ch === 'Smart Ordering' || ch === 'Both';
    }).length;

    statTotal.textContent    = total;
    statPos.textContent      = posEnabled;
    statSmart.textContent    = smartEnabled;
    statDisabled.textContent = total - enabledList.length;
  }

  // ── Render ────────────────────────────────────────────

  function renderChannelBadge(availableIn) {
    var ch = normalizeAvailableIn(availableIn);
    if (ch === 'POS') {
      return '<span class="channel-badge channel-pos">POS</span>';
    }
    if (ch === 'Smart Ordering') {
      return '<span class="channel-badge channel-smart">Smart Ordering</span>';
    }
    return '<span class="channel-badge channel-both">Both (POS &amp; Smart Ordering)</span>';
  }

  function renderTable() {
    if (paymentMethods.length === 0) {
      tbody.innerHTML = '<tr><td colspan="7" class="table-empty">No payment types configured yet.</td></tr>';
      return;
    }

    tbody.innerHTML = paymentMethods.map(function (m) {
      var isEnabled = Number(m.is_enabled) === 1;
      var permanent = isPermanentCash(m);
      return '<tr>' +
        '<td><span class="cell-strong" style="color:var(--text-med);">' + m.display_order + '</span></td>' +
        '<td><span class="cell-strong">' + escapeHtml(m.name) + '</span>' +
          (permanent ? '<span class="badge-permanent">Permanent</span>' : '') +
        '</td>' +
        '<td><span class="badge-code">' + escapeHtml(m.code) + '</span></td>' +
        '<td>' + renderChannelBadge(m.available_in) + '</td>' +
        '<td><span class="badge ' + (isEnabled ? 'badge-active' : 'badge-inactive') + '">' +
          '<span class="dot"></span>' + (isEnabled ? 'Enabled' : 'Disabled') +
        '</span></td>' +
        '<td>' +
          '<label class="toggle-switch">' +
            '<input type="checkbox"' + (isEnabled ? ' checked' : '') +
              ' data-act="toggle" data-id="' + m.id + '" />' +
            '<span class="slider"></span>' +
          '</label>' +
        '</td>' +
        '<td class="actions-col"><div class="row-actions">' +
          '<button class="btn-link edit" data-act="edit" data-id="' + m.id + '">Edit</button>' +
          (permanent
            ? '<span class="badge-locked" title="Cash is permanent and cannot be deleted">Protected</span>'
            : '<button class="btn-link danger" data-act="delete" data-id="' + m.id + '">Delete</button>') +
        '</div></td>' +
      '</tr>';
    }).join('');
  }

  // ── Modal open/close ──────────────────────────────────

  function clearError() {
    formError.textContent = '';
    formError.style.display = 'none';
  }

  function showError(msg) {
    formError.textContent = msg;
    formError.style.display = 'block';
  }

  function setIdentityLock(locked) {
    fieldName.readOnly = locked;
    fieldCode.readOnly = locked;
    if (locked) {
      fieldName.classList.add('field-readonly');
      fieldCode.classList.add('field-readonly');
      cashNote.style.display = 'block';
    } else {
      fieldName.classList.remove('field-readonly');
      fieldCode.classList.remove('field-readonly');
      cashNote.style.display = 'none';
    }
  }

  function openAddModal() {
    modalTitle.textContent = 'Add Payment Type';
    fieldId.value      = '';
    fieldName.value    = '';
    fieldCode.value    = '';
    fieldOrder.value   = paymentMethods.length + 1;
    fieldEnabled.checked = true;
    setSelectedAvailableIn('Both');
    setIdentityLock(false);
    clearError();
    Portal.openModal('payment-modal');
  }

  function openEditModal(id) {
    var method = paymentMethods.filter(function (m) { return m.id === id; })[0];
    if (!method) return;

    modalTitle.textContent = 'Edit Payment Type';
    fieldId.value      = method.id;
    fieldName.value    = method.name;
    fieldCode.value    = method.code;
    fieldOrder.value   = method.display_order;
    fieldEnabled.checked = Number(method.is_enabled) === 1;
    setSelectedAvailableIn(method.available_in);
    setIdentityLock(isPermanentCash(method));
    clearError();
    Portal.openModal('payment-modal');
  }

  function closeModal() {
    Portal.closeModal('payment-modal');
  }

  // ── Save ──────────────────────────────────────────────

  function handleSave() {
    var name         = fieldName.value.trim();
    var code         = fieldCode.value.trim();
    var displayOrder = parseInt(fieldOrder.value, 10) || 0;
    var isEnabled    = fieldEnabled.checked;
    var availableIn  = getSelectedAvailableIn();
    var id           = fieldId.value;

    if (!name) { showError('Payment type name is required.'); return; }
    if (!code) { showError('System code is required.'); return; }

    btnSave.disabled    = true;
    btnSave.textContent = 'Saving…';
    clearError();

    var url    = id ? (API_BASE + '/' + id) : API_BASE;
    var method = id ? 'PUT' : 'POST';

    fetch(url, {
      method: method,
      headers: authHeaders(),
      body: JSON.stringify({
        name: name,
        code: code,
        display_order: displayOrder,
        is_enabled: isEnabled,
        available_in: availableIn,
      }),
    })
      .then(function (res) { return res.json(); })
      .then(function (data) {
        if (data.success) {
          closeModal();
          toast(id ? 'Payment type updated.' : 'Payment type added.');
          loadPaymentMethods();
        } else {
          showError(data.message || 'Failed to save payment type.');
        }
      })
      .catch(function (err) {
        console.error(err);
        showError('Network error saving payment type.');
      })
      .finally(function () {
        btnSave.disabled    = false;
        btnSave.textContent = 'Save Payment Type';
      });
  }

  // ── Toggle ────────────────────────────────────────────

  function togglePayment(id, isEnabled) {
    fetch(API_BASE + '/' + id + '/toggle', {
      method: 'PUT',
      headers: authHeaders(),
      body: JSON.stringify({ is_enabled: isEnabled }),
    })
      .then(function (res) { return res.json(); })
      .then(function (data) {
        if (data.success) {
          toast('Payment type ' + (isEnabled ? 'enabled' : 'disabled') + '.');
        } else {
          alert(data.message || 'Failed to toggle status.');
        }
        loadPaymentMethods();
      })
      .catch(function (err) {
        console.error(err);
        alert('Error updating payment type.');
        loadPaymentMethods();
      });
  }

  // ── Delete ────────────────────────────────────────────

  function deletePayment(id, name) {
    var method = paymentMethods.filter(function (m) { return m.id === id; })[0];
    if (isPermanentCash(method)) {
      alert('Cash is a permanent payment type and cannot be deleted.');
      return;
    }
    Portal.confirmAction({
      title: 'Delete payment type?',
      message: '"' + name + '" will be removed. This cannot be undone.',
      confirmLabel: 'Delete',
      danger: true,
    }).then(function (ok) {
      if (!ok) return;
      fetch(API_BASE + '/' + id, { method: 'DELETE', headers: authHeaders() })
        .then(function (res) { return res.json(); })
        .then(function (data) {
          if (data.success) {
            toast('Payment type deleted.');
            loadPaymentMethods();
          } else {
            alert(data.message || 'Failed to delete payment type.');
          }
        })
        .catch(function (err) {
          console.error(err);
          alert('Error deleting payment type.');
        });
    });
  }

  // ── Wiring ────────────────────────────────────────────

  // Auto-generate code from name when adding.
  fieldName.addEventListener('input', function () {
    if (!fieldId.value) {
      fieldCode.value = fieldName.value
        .toLowerCase()
        .replace(/[^a-z0-9]/g, '_')
        .replace(/_+/g, '_')
        .substring(0, 30);
    }
  });

  btnAdd.addEventListener('click', openAddModal);
  btnCloseModal.addEventListener('click', closeModal);
  btnCancelModal.addEventListener('click', closeModal);
  btnSave.addEventListener('click', handleSave);
  Portal.bindModalDismiss('payment-modal', closeModal);

  // Delegated click handler for table actions (toggle, edit, delete).
  document.getElementById('payments-tbody').addEventListener('change', function (event) {
    var act = event.target.getAttribute('data-act');
    if (act === 'toggle') {
      var id = parseInt(event.target.getAttribute('data-id'), 10);
      togglePayment(id, event.target.checked);
    }
  });

  document.getElementById('payments-tbody').addEventListener('click', function (event) {
    var act = event.target.getAttribute('data-act');
    if (!act) return;
    var id = parseInt(event.target.getAttribute('data-id'), 10);
    var method = paymentMethods.filter(function (m) { return m.id === id; })[0];

    if (act === 'edit')   openEditModal(id);
    if (act === 'delete') deletePayment(id, method ? method.name : 'this method');
  });

  loadPaymentMethods();
})();
