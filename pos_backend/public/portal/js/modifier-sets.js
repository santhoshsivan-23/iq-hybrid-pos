/**
 * Modifier Set management for Normal Backend Admin Panel.
 * Mirrors Smart Ordering Admin Panel's ModifierSetsPage functionality & APIs.
 */
(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var toast = Portal.toast;

  if (!Portal.initPage('modifier-sets')) return;

  var state = {
    page: 1,
    limit: 20,
    search: '',
    status: '',
    total: 0,
    totalPages: 1,
  };

  var sets = [];
  var allProducts = [];
  var allModifiers = [];
  var editingId = null;
  var selectedProductIds = [];
  var selectedModifierIds = [];
  var productSearchQuery = '';
  var modifierSearchQuery = '';
  var searchDebounce = null;

  var host = document.getElementById('table-host');
  var paginationHost = document.getElementById('pagination-host');
  var alertBox = document.getElementById('modal-alert');

  function formatMoney(v) {
    return '₹' + (parseFloat(v) || 0).toFixed(2);
  }

  function statusBadge(status) {
    var active = status !== 'Inactive';
    return '<span class="badge ' + (active ? 'badge-active' : 'badge-inactive') +
      '"><span class="dot"></span>' + (active ? 'Active' : 'Inactive') + '</span>';
  }

  function renderStats(stats) {
    document.getElementById('stat-total').textContent = stats && stats.total !== undefined ? stats.total : state.total;
    document.getElementById('stat-active').textContent = stats && stats.active !== undefined ? stats.active : '—';
    document.getElementById('stat-inactive').textContent = stats && stats.inactive !== undefined ? stats.inactive : '—';
  }

  function pageWindow(current, total) {
    var pages = [];
    for (var p = 1; p <= total; p++) {
      if (p === 1 || p === total || (p >= current - 2 && p <= current + 2)) pages.push(p);
    }
    return pages;
  }

  function renderPagination() {
    if (state.totalPages <= 1) {
      paginationHost.innerHTML = '';
      return;
    }
    var from = (state.page - 1) * state.limit + 1;
    var to = Math.min(state.page * state.limit, state.total);
    var btns = '<button class="pagination-btn" data-page="' + (state.page - 1) + '"' +
      (state.page <= 1 ? ' disabled' : '') + '>&#8592; Prev</button>';
    pageWindow(state.page, state.totalPages).forEach(function (p, idx, arr) {
      if (idx > 0 && p - arr[idx - 1] > 1) btns += '<span class="pagination-ellipsis">…</span>';
      btns += '<button class="pagination-btn' + (p === state.page ? ' active' : '') + '" data-page="' + p + '">' + p + '</button>';
    });
    btns += '<button class="pagination-btn" data-page="' + (state.page + 1) + '"' +
      (state.page >= state.totalPages ? ' disabled' : '') + '>Next &#8594;</button>';

    paginationHost.innerHTML =
      '<div class="pagination-wrap">' +
        '<span class="pagination-info">Showing ' + from + '–' + to + ' of ' + state.total + ' modifier sets</span>' +
        '<div class="pagination-controls">' + btns + '</div>' +
      '</div>';

    paginationHost.querySelectorAll('[data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        if (btn.disabled) return;
        var p = parseInt(btn.getAttribute('data-page'), 10);
        if (p < 1 || p > state.totalPages) return;
        state.page = p;
        loadSets();
      });
    });
  }

  function renderTable() {
    if (state.total === 0 && !state.search && !state.status) {
      host.innerHTML =
        '<div class="state"><h4>No Modifier Sets found</h4>' +
        '<p>Click <strong>+ Add Modifier Set</strong> to group modifiers and link them to products.</p></div>';
      paginationHost.innerHTML = '';
      return;
    }

    if (sets.length === 0) {
      host.innerHTML =
        '<div class="state"><h4>No matches</h4><p>No Modifier Sets match your current search or filter.</p></div>';
      paginationHost.innerHTML = '';
      return;
    }

    host.innerHTML =
      '<div class="table-wrap"><table><thead><tr>' +
        '<th>Modifier Set Name</th><th>Min / Max Limits</th><th>Assigned Products</th>' +
        '<th>Modifiers Included</th><th>Status</th><th class="actions-col">Actions</th>' +
      '</tr></thead><tbody>' +
      sets.map(function (ms) {
        var prods = ms.products || [];
        var mods = ms.modifiers || [];

        var prodChips = prods.length === 0
          ? '<span style="color:#94a3b8;font-size:12px;">No products linked</span>'
          : '<div class="mod-chip-list">' +
              prods.slice(0, 4).map(function (p) {
                return '<span class="mod-chip">' + escapeHtml(p.name) + '</span>';
              }).join('') +
              (prods.length > 4 ? '<span class="mod-chip">+' + (prods.length - 4) + ' more</span>' : '') +
            '</div>';

        var modChips =
          '<div class="mod-chip-list">' +
            mods.slice(0, 4).map(function (m) {
              return '<span class="mod-chip price-chip">' + escapeHtml(m.name) + ' (+' + escapeHtml(formatMoney(m.price)) + ')</span>';
            }).join('') +
            (mods.length > 4 ? '<span class="mod-chip">+' + (mods.length - 4) + ' more</span>' : '') +
          '</div>';

        return '<tr>' +
          '<td><div class="cell-strong">' + escapeHtml(ms.name) + '</div></td>' +
          '<td><span class="badge badge-primary">Min ' + ms.min_selection + ' · Max ' + ms.max_selection + '</span></td>' +
          '<td>' + prodChips + '</td>' +
          '<td>' + modChips + '</td>' +
          '<td>' + statusBadge(ms.status) + '</td>' +
          '<td class="actions-col"><div class="row-actions">' +
            '<button class="btn-link edit" data-act="edit" data-id="' + ms.id + '">Edit</button>' +
            '<button class="btn-link danger" data-act="delete" data-id="' + ms.id + '">Delete</button>' +
          '</div></td>' +
        '</tr>';
      }).join('') +
      '</tbody></table></div>';

    renderPagination();
  }

  function loadSets() {
    host.innerHTML = '<div class="state"><div class="spinner"></div><p>Loading modifier sets…</p></div>';
    paginationHost.innerHTML = '';
    var qs = new URLSearchParams({
      page: String(state.page),
      limit: String(state.limit),
    });
    if (state.search) qs.set('search', state.search);
    if (state.status) qs.set('status', state.status);

    return Api.get('/api/modifier-sets?' + qs.toString())
      .then(function (res) {
        sets = res.modifier_sets || [];
        state.total = res.total || 0;
        state.totalPages = res.totalPages || 1;
        renderStats(res.stats);
        renderTable();
      })
      .catch(function (err) {
        host.innerHTML = '<div class="state"><h4>Could not load modifier sets</h4><p>' +
          escapeHtml(err.message) + '</p></div>';
      });
  }

  function loadPickersCatalog() {
    return Promise.all([
      Api.get('/api/products?all=true'),
      Api.get('/api/modifiers?all=true'),
    ])
      .then(function (results) {
        allProducts = (results[0].products || []).filter(function (p) {
          return p.product_type !== 'combo';
        });
        allModifiers = results[1].modifiers || [];
      })
      .catch(function (err) {
        toast(err.message || 'Could not load products or modifiers for selection.', 'error');
      });
  }

  function getFilteredProducts() {
    var q = productSearchQuery.trim().toLowerCase();
    if (!q) return allProducts;
    return allProducts.filter(function (p) {
      return String(p.name || '').toLowerCase().indexOf(q) >= 0 ||
        String(p.sku || '').toLowerCase().indexOf(q) >= 0 ||
        String(p.category_name || '').toLowerCase().indexOf(q) >= 0;
    });
  }

  function getFilteredModifiers() {
    var q = modifierSearchQuery.trim().toLowerCase();
    if (!q) return allModifiers;
    return allModifiers.filter(function (m) {
      return String(m.name || '').toLowerCase().indexOf(q) >= 0;
    });
  }

  function findProduct(pid) {
    for (var i = 0; i < allProducts.length; i++) {
      if (Number(allProducts[i].id) === Number(pid)) return allProducts[i];
    }
    return null;
  }

  function findModifier(mid) {
    for (var i = 0; i < allModifiers.length; i++) {
      if (Number(allModifiers[i].id) === Number(mid)) return allModifiers[i];
    }
    return null;
  }

  function renderProductPicker() {
    var heading = document.getElementById('selected-products-heading');
    heading.textContent = 'Assign Products (' + selectedProductIds.length + ' selected)';

    var clearBtn = document.getElementById('btn-clear-products');
    clearBtn.style.display = selectedProductIds.length > 0 ? 'inline-block' : 'none';

    var chipsHost = document.getElementById('selected-product-chips');
    chipsHost.innerHTML = selectedProductIds.map(function (pid) {
      var p = findProduct(pid);
      return '<span class="mod-chip removable" data-remove-pid="' + pid + '" title="Click to remove">' +
        escapeHtml(p ? p.name : 'Product #' + pid) +
        '<button type="button" class="mod-chip-remove">&times;</button>' +
      '</span>';
    }).join('');

    var filtered = getFilteredProducts();
    var listHost = document.getElementById('product-picker-list');
    if (filtered.length === 0) {
      listHost.innerHTML = '<div style="padding:14px;text-align:center;color:#94a3b8;font-size:12.5px;">No matching products found.</div>';
      return;
    }

    listHost.innerHTML = filtered.map(function (p) {
      var checked = selectedProductIds.indexOf(Number(p.id)) >= 0;
      return '<label class="mod-selector-row' + (checked ? ' selected' : '') + '">' +
        '<span class="mod-selector-row-left">' +
          '<input type="checkbox" data-toggle-pid="' + p.id + '"' + (checked ? ' checked' : '') + ' />' +
          '<span><span class="mod-selector-name">' + escapeHtml(p.name) + '</span>' +
            (p.category_name ? '<span class="mod-selector-meta"> · ' + escapeHtml(p.category_name) + '</span>' : '') +
          '</span>' +
        '</span>' +
        '<span class="mod-selector-meta">' + escapeHtml(formatMoney(p.price)) + '</span>' +
      '</label>';
    }).join('');
  }

  function renderModifierPicker() {
    var heading = document.getElementById('selected-modifiers-heading');
    heading.textContent = 'Select Modifiers * (' + selectedModifierIds.length + ' selected)';

    var chipsHost = document.getElementById('selected-modifier-chips');
    chipsHost.innerHTML = selectedModifierIds.map(function (mid) {
      var m = findModifier(mid);
      var label = m ? (m.name + ' (+' + formatMoney(m.price) + ')') : ('Modifier #' + mid);
      return '<span class="mod-chip price-chip" style="cursor:pointer;" data-remove-mid="' + mid + '" title="Click to remove">' +
        escapeHtml(label) +
        '<button type="button" class="mod-chip-remove">&times;</button>' +
      '</span>';
    }).join('');

    var filtered = getFilteredModifiers();
    var listHost = document.getElementById('modifier-picker-list');
    if (filtered.length === 0) {
      listHost.innerHTML = '<div style="padding:14px;text-align:center;color:#94a3b8;font-size:12.5px;">No modifiers found. Create modifiers first in the Add Modifier section.</div>';
      return;
    }

    listHost.innerHTML = filtered.map(function (m) {
      var checked = selectedModifierIds.indexOf(Number(m.id)) >= 0;
      return '<label class="mod-selector-row' + (checked ? ' selected' : '') + '">' +
        '<span class="mod-selector-row-left">' +
          '<input type="checkbox" data-toggle-mid="' + m.id + '"' + (checked ? ' checked' : '') + ' />' +
          '<span class="mod-selector-name">' + escapeHtml(m.name) +
            (m.status === 'Inactive' ? ' <span class="badge badge-inactive" style="margin-left:6px;">Inactive</span>' : '') +
          '</span>' +
        '</span>' +
        '<span class="mod-chip price-chip">+' + escapeHtml(formatMoney(m.price)) + '</span>' +
      '</label>';
    }).join('');
  }

  function showAlert(msg) {
    alertBox.textContent = msg;
    alertBox.className = 'alert alert-error show';
  }

  function clearAlert() {
    alertBox.className = 'alert alert-error';
  }

  function openModal(ms) {
    loadPickersCatalog().then(function () {
      editingId = ms ? ms.id : null;
      document.getElementById('modal-title').textContent = ms ? 'Edit Modifier Set' : 'Add Modifier Set';
      document.getElementById('modal-save').textContent = ms ? 'Save Changes' : 'Create Modifier Set';
      document.getElementById('set_name').value = ms ? (ms.name || '') : '';
      document.getElementById('set_status').value = ms && ms.status === 'Inactive' ? 'Inactive' : 'Active';
      document.getElementById('set_min').value = ms && ms.min_selection !== undefined ? String(ms.min_selection) : '0';
      document.getElementById('set_max').value = ms && ms.max_selection !== undefined ? String(ms.max_selection) : '1';
      selectedProductIds = ms && Array.isArray(ms.product_ids) ? ms.product_ids.map(Number) : [];
      selectedModifierIds = ms && Array.isArray(ms.modifier_ids) ? ms.modifier_ids.map(Number) : [];
      productSearchQuery = '';
      modifierSearchQuery = '';
      document.getElementById('product-picker-search').value = '';
      document.getElementById('modifier-picker-search').value = '';
      clearAlert();
      renderProductPicker();
      renderModifierPicker();
      Portal.openModal('modifier-set-modal');
      document.getElementById('set_name').focus();
    });
  }

  function closeModal() {
    Portal.closeModal('modifier-set-modal');
    editingId = null;
  }

  function submit(event) {
    event.preventDefault();
    clearAlert();

    var cleanName = String(document.getElementById('set_name').value || '').trim();
    var statusVal = document.getElementById('set_status').value === 'Inactive' ? 'Inactive' : 'Active';
    var minVal = Number(document.getElementById('set_min').value);
    var maxVal = Number(document.getElementById('set_max').value);

    if (!cleanName) {
      showAlert('Modifier Set Name is required.');
      return;
    }
    if (!Number.isInteger(minVal) || minVal < 0) {
      showAlert('Minimum Selection must be a whole number >= 0.');
      return;
    }
    if (!Number.isInteger(maxVal) || maxVal < 1) {
      showAlert('Maximum Selection must be a whole number >= 1.');
      return;
    }
    if (minVal > maxVal) {
      showAlert('Minimum Selection cannot be greater than Maximum Selection.');
      return;
    }
    if (selectedModifierIds.length === 0) {
      showAlert('Select at least 1 modifier for this Modifier Set.');
      return;
    }

    var saveBtn = document.getElementById('modal-save');
    saveBtn.disabled = true;
    saveBtn.textContent = 'Saving…';

    var payload = {
      name: cleanName,
      status: statusVal,
      min_selection: minVal,
      max_selection: maxVal,
      product_ids: selectedProductIds,
      modifier_ids: selectedModifierIds,
    };

    var req = editingId
      ? Api.put('/api/modifier-sets/' + editingId, payload)
      : Api.post('/api/modifier-sets', payload);

    req
      .then(function () {
        toast(editingId ? 'Modifier Set updated successfully.' : 'Modifier Set created successfully.');
        var wasEdit = !!editingId;
        closeModal();
        if (!wasEdit) state.page = 1;
        return loadSets();
      })
      .catch(function (err) {
        showAlert(err.message || 'Failed to save Modifier Set.');
      })
      .finally(function () {
        saveBtn.disabled = false;
        saveBtn.textContent = editingId ? 'Save Changes' : 'Create Modifier Set';
      });
  }

  function remove(ms) {
    var linkedCount = (ms.products || []).length;
    var msg = linkedCount > 0
      ? 'This Modifier Set is currently linked to ' + linkedCount + ' product(s). Deleting it removes those product links for future orders while preserving all past orders and reports.'
      : 'Deleting this Modifier Set preserves all past orders and reports unchanged.';

    Portal.confirmAction({
      title: 'Delete "' + ms.name + '"?',
      message: msg,
      confirmLabel: 'Delete Modifier Set',
      danger: true,
    }).then(function (ok) {
      if (!ok) return;
      Api.del('/api/modifier-sets/' + ms.id)
        .then(function () {
          toast('Modifier Set deleted successfully.');
          return loadSets();
        })
        .catch(function (err) {
          toast(err.message || 'Failed to delete Modifier Set.', 'error');
        });
    });
  }

  host.addEventListener('click', function (event) {
    var act = event.target.getAttribute('data-act');
    if (!act) return;
    var id = parseInt(event.target.getAttribute('data-id'), 10);
    var ms = sets.filter(function (s) { return s.id === id; })[0];
    if (!ms) return;
    if (act === 'edit') openModal(ms);
    else if (act === 'delete') remove(ms);
  });

  document.getElementById('add-btn').addEventListener('click', function () {
    openModal(null);
  });
  document.getElementById('modal-close').addEventListener('click', closeModal);
  document.getElementById('modal-cancel').addEventListener('click', closeModal);
  document.getElementById('modifier-set-form').addEventListener('submit', submit);
  Portal.bindModalDismiss('modifier-set-modal', closeModal);

  document.getElementById('product-picker-search').addEventListener('input', function (e) {
    productSearchQuery = e.target.value || '';
    renderProductPicker();
  });
  document.getElementById('modifier-picker-search').addEventListener('input', function (e) {
    modifierSearchQuery = e.target.value || '';
    renderModifierPicker();
  });

  document.getElementById('btn-select-filtered-products').addEventListener('click', function () {
    var filtered = getFilteredProducts();
    var map = {};
    selectedProductIds.forEach(function (id) { map[id] = true; });
    filtered.forEach(function (p) { map[Number(p.id)] = true; });
    selectedProductIds = Object.keys(map).map(Number);
    renderProductPicker();
  });

  document.getElementById('btn-clear-products').addEventListener('click', function () {
    selectedProductIds = [];
    renderProductPicker();
  });

  document.getElementById('selected-product-chips').addEventListener('click', function (e) {
    var chip = e.target.closest('[data-remove-pid]');
    if (!chip) return;
    var pid = Number(chip.getAttribute('data-remove-pid'));
    selectedProductIds = selectedProductIds.filter(function (x) { return x !== pid; });
    renderProductPicker();
  });

  document.getElementById('product-picker-list').addEventListener('change', function (e) {
    var pidRaw = e.target.getAttribute('data-toggle-pid');
    if (!pidRaw) return;
    var pid = Number(pidRaw);
    if (e.target.checked) {
      if (selectedProductIds.indexOf(pid) < 0) selectedProductIds.push(pid);
    } else {
      selectedProductIds = selectedProductIds.filter(function (x) { return x !== pid; });
    }
    renderProductPicker();
  });

  document.getElementById('selected-modifier-chips').addEventListener('click', function (e) {
    var chip = e.target.closest('[data-remove-mid]');
    if (!chip) return;
    var mid = Number(chip.getAttribute('data-remove-mid'));
    selectedModifierIds = selectedModifierIds.filter(function (x) { return x !== mid; });
    renderModifierPicker();
  });

  document.getElementById('modifier-picker-list').addEventListener('change', function (e) {
    var midRaw = e.target.getAttribute('data-toggle-mid');
    if (!midRaw) return;
    var mid = Number(midRaw);
    if (e.target.checked) {
      if (selectedModifierIds.indexOf(mid) < 0) selectedModifierIds.push(mid);
    } else {
      selectedModifierIds = selectedModifierIds.filter(function (x) { return x !== mid; });
    }
    renderModifierPicker();
  });

  document.getElementById('status-filter').addEventListener('change', function (e) {
    state.status = e.target.value;
    state.page = 1;
    loadSets();
  });

  document.getElementById('search').addEventListener('input', function (e) {
    clearTimeout(searchDebounce);
    var term = e.target.value.trim();
    searchDebounce = setTimeout(function () {
      state.search = term;
      state.page = 1;
      loadSets();
    }, 250);
  });

  loadSets();
  loadPickersCatalog();
})();
