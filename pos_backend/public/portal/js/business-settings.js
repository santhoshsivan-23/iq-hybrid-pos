/* Business Settings: Tax, Payments, Round-Off */
(function () {
  'use strict';

  // Guard: redirect to login if not an Admin, draw sidebar.
  var user = Portal.initPage('business-settings');
  if (!user) return;

  var escapeHtml = Portal.escapeHtml;
  var toast = Portal.toast;
  var openModal = Portal.openModal;
  var closeModal = Portal.closeModal;
  var bindDismiss = Portal.bindModalDismiss;
  var confirmAction = Portal.confirmAction;

  var API_SETTINGS = '/api/settings';
  var API_PAYMENTS = '/api/payment-methods';

  // Extract business_id from URL query params or session user
  var urlParams = new URLSearchParams(window.location.search);
  var urlBizId = urlParams.get('business_id') || urlParams.get('businessId');
  var sessionUser = (Portal.Session && Portal.Session.user) ? Portal.Session.user() : null;
  var businessId = urlBizId || (user && user.business_id) || (sessionUser && sessionUser.business_id) || '';

  // Synchronize URL query parameter with business_id if present but not in URL
  if (businessId && !urlParams.get('business_id')) {
    try {
      var initialUrl = new URL(window.location.href);
      initialUrl.searchParams.set('business_id', businessId);
      window.history.replaceState({}, '', initialUrl.toString());
    } catch (_) { }
  }

  function withBizQuery(path) {
    if (!businessId) return path;
    var sep = path.indexOf('?') !== -1 ? '&' : '?';
    return path + sep + 'business_id=' + encodeURIComponent(businessId);
  }

  function authHeaders() {
    var token = Portal.Session.token();
    var h = { 'Content-Type': 'application/json' };
    if (token) h.Authorization = 'Bearer ' + token;
    if (businessId) {
      h['X-Business-Id'] = String(businessId);
    }
    return h;
  }

  // ══════════════════════════════════════════════════════════
  // TAB NAVIGATION
  // ══════════════════════════════════════════════════════════
  var tabButtons = document.querySelectorAll('.settings-tab');
  var tabPanes = {
    tax: document.getElementById('tab-pane-tax'),
    payments: document.getElementById('tab-pane-payments'),
    roundoff: document.getElementById('tab-pane-roundoff'),
  };

  function switchTab(tabKey) {
    if (!tabPanes[tabKey]) tabKey = 'tax';

    tabButtons.forEach(function (btn) {
      if (btn.getAttribute('data-tab') === tabKey) {
        btn.classList.add('active');
      } else {
        btn.classList.remove('active');
      }
    });

    Object.keys(tabPanes).forEach(function (key) {
      if (key === tabKey) {
        tabPanes[key].classList.add('active');
      } else {
        tabPanes[key].classList.remove('active');
      }
    });

    // Update URL hash/query without page reload
    try {
      var url = new URL(window.location.href);
      url.searchParams.set('tab', tabKey);
      if (businessId && !url.searchParams.get('business_id')) {
        url.searchParams.set('business_id', businessId);
      }
      window.history.replaceState({}, '', url.toString());
    } catch (_) { }

    if (tabKey === 'tax') {
      fetchTaxSettings();
    }
  }

  tabButtons.forEach(function (btn) {
    btn.addEventListener('click', function () {
      switchTab(btn.getAttribute('data-tab'));
    });
  });

  // Check URL params on initial load
  var initialTab = 'tax';
  try {
    var params = new URLSearchParams(window.location.search);
    if (params.get('tab') && tabPanes[params.get('tab')]) {
      initialTab = params.get('tab');
    }
  } catch (e) { }

  switchTab(initialTab);

  // ══════════════════════════════════════════════════════════
  // 1. TAX CONFIGURATION
  // ══════════════════════════════════════════════════════════
  var taxInput = document.getElementById('tax-percentage-input');
  var taxForm = document.getElementById('tax-form');
  var btnSaveTax = document.getElementById('btn-save-tax');

    function loadTaxSettings(data) {
      var raw = null;
      if (data !== null && data !== undefined) {
        if (typeof data === 'number' || typeof data === 'string') {
          raw = data;
        } else if (data.tax_percentage !== undefined) {
          raw = data.tax_percentage;
        } else if (data.settings && data.settings.tax_percentage !== undefined) {
          raw = data.settings.tax_percentage;
        }
      }
      if (raw === null || raw === undefined) {
        raw = '5.00';
      }
      var parsed = parseFloat(raw);
      taxInput.value = Number.isFinite(parsed) ? parsed.toFixed(2) : '5.00';
    }

    function fetchTaxSettings() {
      var url = withBizQuery(API_SETTINGS + '/tax');
      return fetch(url, {
        method: 'GET',
        headers: authHeaders(),
      })
        .then(function (res) { return res.json(); })
        .then(function (data) {
          if (data && data.success) {
            loadTaxSettings(data);
          }
        })
        .catch(function (err) {
          console.error('Failed to load tax settings from /api/settings/tax:', err);
        });
    }

    taxForm.addEventListener('submit', function (e) {
      e.preventDefault();
      var val = parseFloat(taxInput.value);
      if (isNaN(val) || val < 0 || val > 100) {
        toast('Please enter a valid tax percentage between 0 and 100.', 'error');
        return;
      }

      btnSaveTax.disabled = true;
      btnSaveTax.textContent = 'Saving…';

        fetch(withBizQuery(API_SETTINGS), {
        method: 'POST',
        headers: authHeaders(),
        body: JSON.stringify({
          business_id: businessId,
          setting_key: 'tax_percentage',
          setting_value: val.toFixed(2),
        }),
      })
        .then(function (res) { return res.json(); })
        .then(function (data) {
          btnSaveTax.disabled = false;
          btnSaveTax.textContent = 'Save Tax Configuration';
          if (data.success) {
            toast('Tax configuration saved successfully.', 'success');
            if (data.value !== undefined) {
              loadTaxSettings(data.value);
            }
          } else {
            toast(data.message || 'Failed to save tax configuration.', 'error');
          }
        })
        .catch(function (err) {
          console.error(err);
          btnSaveTax.disabled = false;
          btnSaveTax.textContent = 'Save Tax Configuration';
          toast('Network error saving tax configuration.', 'error');
        });
    });

    // ══════════════════════════════════════════════════════════
    // 2. PAYMENT CONFIGURATION
    // ══════════════════════════════════════════════════════════
    var paymentMethods = [];
    var paymentsTbody = document.getElementById('payments-tbody');
    var statTotal = document.getElementById('stat-total');
    var statPos = document.getElementById('stat-pos');
    var statSmart = document.getElementById('stat-smart');
    var statDisabled = document.getElementById('stat-disabled');

    var modalTitle = document.getElementById('payment-modal-title');
    var fieldId = document.getElementById('field-id');
    var fieldName = document.getElementById('field-name');
    var fieldCode = document.getElementById('field-code');
    var fieldOrder = document.getElementById('field-order');
    var fieldEnabled = document.getElementById('field-enabled');
    var cashNote = document.getElementById('permanent-cash-note');
    var formError = document.getElementById('payment-form-error');

    var btnAddPayment = document.getElementById('btn-add-payment');
    var btnCloseModal = document.getElementById('btn-close-modal');
    var btnCancelModal = document.getElementById('btn-cancel-modal');
    var btnSavePayment = document.getElementById('btn-save-payment');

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

    function loadPaymentMethods() {
      paymentsTbody.innerHTML = '<tr><td colspan="7" class="table-empty">Loading payment types…</td></tr>';
      var url = withBizQuery(API_PAYMENTS);
      return fetch(url, {
        method: 'GET',
        headers: authHeaders(),
      })
        .then(function (res) { return res.json(); })
        .then(function (data) {
          if (data.success && Array.isArray(data.payment_methods)) {
            paymentMethods = data.payment_methods;
            renderPaymentsTable();
            updatePaymentStats();
          } else {
            paymentsTbody.innerHTML = '<tr><td colspan="7" class="table-empty">' +
              escapeHtml(data.message || 'Failed to load payment types.') + '</td></tr>';
          }
        })
        .catch(function (err) {
          console.error(err);
          paymentsTbody.innerHTML = '<tr><td colspan="7" class="table-empty">Network error loading payment types.</td></tr>';
        });
    }

    function updatePaymentStats() {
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

      statTotal.textContent = total;
      statPos.textContent = posEnabled;
      statSmart.textContent = smartEnabled;
      statDisabled.textContent = total - enabledList.length;
    }

    function renderChannelBadge(availableIn) {
      var ch = normalizeAvailableIn(availableIn);
      if (ch === 'POS') {
        return '<span class="channel-badge channel-pos">POS</span>';
      }
      if (ch === 'Smart Ordering') {
        return '<span class="channel-badge channel-smart">Smart Ordering</span>';
      }
      return '<span class="channel-badge channel-both">Both</span>';
    }

    function renderPaymentsTable() {
      if (paymentMethods.length === 0) {
        paymentsTbody.innerHTML = '<tr><td colspan="7" class="table-empty">No payment types configured yet.</td></tr>';
        return;
      }

      paymentsTbody.innerHTML = paymentMethods.map(function (m) {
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

    function showPaymentError(msg) {
      if (!msg) {
        formError.style.display = 'none';
        formError.textContent = '';
      } else {
        formError.style.display = 'block';
        formError.textContent = msg;
      }
    }

    function openPaymentAddModal() {
      modalTitle.textContent = 'Add Payment Type';
      fieldId.value = '';
      fieldName.value = '';
      fieldName.readOnly = false;
      fieldName.classList.remove('field-readonly');
      fieldCode.value = '';
      fieldCode.readOnly = false;
      fieldCode.classList.remove('field-readonly');
      var maxOrder = paymentMethods.reduce(function (max, m) {
        return Math.max(max, Number(m.display_order) || 0);
      }, 0);
      fieldOrder.value = maxOrder + 1;
      fieldEnabled.checked = true;
      cashNote.style.display = 'none';
      setSelectedAvailableIn('Both');
      showPaymentError('');
      openModal('payment-modal');
      fieldName.focus();
    }

    function openPaymentEditModal(m) {
      modalTitle.textContent = 'Edit Payment Type';
      fieldId.value = m.id;
      fieldName.value = m.name;
      fieldCode.value = m.code;
      fieldOrder.value = m.display_order;
      fieldEnabled.checked = Number(m.is_enabled) === 1;
      setSelectedAvailableIn(m.available_in);

      var permanent = isPermanentCash(m);
      fieldName.readOnly = permanent;
      fieldCode.readOnly = permanent;
      fieldName.classList.toggle('field-readonly', permanent);
      fieldCode.classList.toggle('field-readonly', permanent);
      cashNote.style.display = permanent ? 'block' : 'none';

      showPaymentError('');
      openModal('payment-modal');
    }

    function savePayment() {
      var id = fieldId.value;
      var name = fieldName.value.trim();
      var code = fieldCode.value.trim().toLowerCase();
      var displayOrder = parseInt(fieldOrder.value, 10);
      var isEnabled = fieldEnabled.checked;
      var availableIn = getSelectedAvailableIn();

      if (!name) {
        showPaymentError('Payment type name is required.');
        fieldName.focus();
        return;
      }
      if (!code) {
        showPaymentError('Identifier code is required.');
        fieldCode.focus();
        return;
      }

      btnSavePayment.disabled = true;
      btnSavePayment.textContent = 'Saving…';
      showPaymentError('');

      var isEdit = Boolean(id);
      var url = withBizQuery(isEdit ? (API_PAYMENTS + '/' + id) : API_PAYMENTS);
      var method = isEdit ? 'PUT' : 'POST';

      fetch(url, {
        method: method,
        headers: authHeaders(),
        body: JSON.stringify({
          business_id: businessId,
          name: name,
          code: code,
          display_order: isNaN(displayOrder) ? 1 : displayOrder,
          is_enabled: isEnabled,
          available_in: availableIn,
        }),
      })
        .then(function (res) { return res.json().then(function (data) { return { status: res.status, data: data }; }); })
        .then(function (res) {
          btnSavePayment.disabled = false;
          btnSavePayment.textContent = 'Save Payment Type';

          if (res.data.success) {
            closeModal('payment-modal');
            toast(isEdit ? 'Payment type updated.' : 'Payment type added.', 'success');
            loadPaymentMethods();
          } else {
            showPaymentError(res.data.message || 'Could not save payment type.');
          }
        })
        .catch(function (err) {
          console.error(err);
          btnSavePayment.disabled = false;
          btnSavePayment.textContent = 'Save Payment Type';
          showPaymentError('Network error saving payment type.');
        });
    }

    function togglePayment(id, enable) {
        var url = withBizQuery(API_PAYMENTS + '/' + id + '/toggle');
        fetch(url, {
          method: 'PUT',
          headers: authHeaders(),
        body: JSON.stringify({
          business_id: businessId,
          is_enabled: enable,
        }),
    })
      .then(function (res) { return res.json(); })
      .then(function (data) {
        if (data.success) {
          toast(data.message || 'Payment status updated.', 'success');
          loadPaymentMethods();
        } else {
          toast(data.message || 'Failed to update status.', 'error');
          loadPaymentMethods();
        }
      })
      .catch(function (err) {
        console.error(err);
        toast('Network error updating status.', 'error');
        loadPaymentMethods();
      });
  }

  function deletePayment(m) {
    if (isPermanentCash(m)) {
      toast('Cash is a permanent payment type and cannot be deleted.', 'error');
      return;
    }

    confirmAction({
      title: 'Delete Payment Type',
      message: 'Delete "' + m.name + '"? Orders that used this payment type will keep their record, but it will no longer be available for new transactions.',
      confirmLabel: 'Delete',
      danger: true,
    }).then(function (confirmed) {
      if (!confirmed) return;

        var url = withBizQuery(API_PAYMENTS + '/' + m.id);
        fetch(url, {
          method: 'DELETE',
          headers: authHeaders(),
        body: JSON.stringify({
          business_id: businessId,
        }),
      })
      .then(function (res) { return res.json(); })
      .then(function (data) {
        if (data.success) {
          toast('Payment type deleted.', 'success');
          loadPaymentMethods();
        } else {
          toast(data.message || 'Failed to delete payment type.', 'error');
        }
      })
      .catch(function (err) {
        console.error(err);
        toast('Network error deleting payment type.', 'error');
      });
  });
}

  // Payments event listeners
  btnAddPayment.addEventListener('click', openPaymentAddModal);
btnCloseModal.addEventListener('click', function () { closeModal('payment-modal'); });
btnCancelModal.addEventListener('click', function () { closeModal('payment-modal'); });
btnSavePayment.addEventListener('click', savePayment);
bindDismiss('payment-modal');

paymentsTbody.addEventListener('click', function (e) {
  var act = e.target.getAttribute('data-act');
  var id = e.target.getAttribute('data-id');
  if (!act || !id) return;

  var m = paymentMethods.find(function (item) { return String(item.id) === String(id); });
  if (!m) return;

  if (act === 'edit') {
    openPaymentEditModal(m);
  } else if (act === 'delete') {
    deletePayment(m);
  }
});

paymentsTbody.addEventListener('change', function (e) {
  var act = e.target.getAttribute('data-act');
  var id = e.target.getAttribute('data-id');
  if (act === 'toggle' && id) {
    togglePayment(id, e.target.checked);
  }
});


// ══════════════════════════════════════════════════════════
// 3. ROUND-OFF CONFIGURATION (NEW)
// ══════════════════════════════════════════════════════════
var toggleRoundoffEnabled = document.getElementById('toggle-roundoff-enabled');
var roundoffStatusLabel = document.getElementById('roundoff-status-label');
var roundoffCards = document.querySelectorAll('.roundoff-card');
var btnSaveRoundoff = document.getElementById('btn-save-roundoff');
var previewCalcInput = document.getElementById('preview-calc-input');
var calcOrigDisplay = document.getElementById('calc-orig-display');
var calcDiffDisplay = document.getElementById('calc-diff-display');
var calcPayableDisplay = document.getElementById('calc-payable-display');

var currentRoundoff = {
  enabled: true,
  type: 'Round Up',
  value: '0.05',
};

/**
 * Pure integer cents round-off calculation (exact same as backend).
 */
function computeRoundOffJs(amount, enabled, type, valueStr) {
  var num = parseFloat(amount);
  if (!Number.isFinite(num) || num <= 0) {
    return { original: 0, adjustment: 0, payable: 0 };
  }

  if (!enabled) {
    var orig2 = Math.round(num * 100) / 100;
    return { original: orig2, adjustment: 0, payable: orig2 };
  }

  var step = parseFloat(valueStr);
  if (!Number.isFinite(step) || step <= 0) {
    step = 0.05;
  }

  var amountCents = Math.round(num * 100);
  var stepCents = Math.round(step * 100);

  var roundedCents;
  if (String(type).toLowerCase().indexOf('down') !== -1) {
    roundedCents = Math.floor(amountCents / stepCents) * stepCents;
  } else {
    roundedCents = Math.ceil(amountCents / stepCents) * stepCents;
  }

  var adjustmentCents = roundedCents - amountCents;

  return {
    original: amountCents / 100,
    adjustment: adjustmentCents / 100,
    payable: roundedCents / 100,
  };
}

function updateCalcPreview() {
  var rawAmount = parseFloat(previewCalcInput.value) || 0;
  var isEnabled = toggleRoundoffEnabled.checked;
  var res = computeRoundOffJs(rawAmount, isEnabled, currentRoundoff.type, currentRoundoff.value);

  calcOrigDisplay.textContent = '$' + res.original.toFixed(2);

  if (res.adjustment > 0) {
    calcDiffDisplay.textContent = '+$' + res.adjustment.toFixed(2);
    calcDiffDisplay.className = 'badge-diff-pos';
  } else if (res.adjustment < 0) {
    calcDiffDisplay.textContent = '-$' + Math.abs(res.adjustment).toFixed(2);
    calcDiffDisplay.className = 'badge-diff-neg';
  } else {
    calcDiffDisplay.textContent = '$0.00';
    calcDiffDisplay.className = 'badge-diff-zero';
  }

  calcPayableDisplay.textContent = '$' + res.payable.toFixed(2);
}

function selectRoundOffOption(type, value) {
  currentRoundoff.type = type;
  currentRoundoff.value = value;

  roundoffCards.forEach(function (card) {
    var cType = card.getAttribute('data-type');
    var cVal = card.getAttribute('data-value');
    var radio = card.querySelector('input[type="radio"]');
    var isSelected = (cType === type && cVal === value);

    card.classList.toggle('selected', isSelected);
    if (radio) radio.checked = isSelected;
  });

  updateCalcPreview();
}

function loadRoundOffSettings(settings) {
  var enabled = settings.round_off_enabled === 'true' || settings.round_off_enabled === '1' || settings.round_off_enabled === true;
  // Default to true if not set yet, or false depending on setting
  if (settings.round_off_enabled === undefined) {
    enabled = true;
  }
  var type = settings.round_off_type || 'Round Up';
  var value = settings.round_off_value || '0.05';

  currentRoundoff.enabled = enabled;
  currentRoundoff.type = type;
  currentRoundoff.value = value;

  toggleRoundoffEnabled.checked = enabled;
  roundoffStatusLabel.textContent = enabled ? 'Enabled' : 'Disabled';

  selectRoundOffOption(type, value);
}

toggleRoundoffEnabled.addEventListener('change', function () {
  currentRoundoff.enabled = toggleRoundoffEnabled.checked;
  roundoffStatusLabel.textContent = currentRoundoff.enabled ? 'Enabled' : 'Disabled';
  updateCalcPreview();
});

roundoffCards.forEach(function (card) {
  card.addEventListener('click', function () {
    var type = card.getAttribute('data-type');
    var val = card.getAttribute('data-value');
    selectRoundOffOption(type, val);
  });
});

previewCalcInput.addEventListener('input', updateCalcPreview);

btnSaveRoundoff.addEventListener('click', function () {
  btnSaveRoundoff.disabled = true;
  btnSaveRoundoff.textContent = 'Saving…';

    fetch(withBizQuery(API_SETTINGS), {
    method: 'POST',
    headers: authHeaders(),
    body: JSON.stringify({
      business_id: businessId,
      settings: {
        round_off_enabled: currentRoundoff.enabled ? 'true' : 'false',
        round_off_type: currentRoundoff.type,
        round_off_value: currentRoundoff.value,
      },
    }),
  })
    .then(function (res) { return res.json(); })
    .then(function (data) {
      btnSaveRoundoff.disabled = false;
      btnSaveRoundoff.textContent = 'Save Round-Off Configuration';
      if (data.success) {
        toast('Round-off configuration saved successfully.', 'success');
      } else {
        toast(data.message || 'Failed to save round-off configuration.', 'error');
      }
    })
    .catch(function (err) {
      console.error(err);
      btnSaveRoundoff.disabled = false;
      btnSaveRoundoff.textContent = 'Save Round-Off Configuration';
      toast('Network error saving round-off configuration.', 'error');
    });
});

// ══════════════════════════════════════════════════════════
// INITIAL DATA FETCH
// ══════════════════════════════════════════════════════════
function initAllSettings() {
  var url = withBizQuery(API_SETTINGS);
  fetch(url, {
    method: 'GET',
    headers: authHeaders(),
  })
    .then(function (res) { return res.json(); })
    .then(function (data) {
      if (data.success && data.settings) {
        loadTaxSettings(data.settings);
        loadRoundOffSettings(data.settings);
      } else {
        fetchTaxSettings();
      }
    })
    .catch(function (err) {
      console.error('Failed to load settings:', err);
      fetchTaxSettings();
    });

  loadPaymentMethods();
}

initAllSettings();

}) ();

