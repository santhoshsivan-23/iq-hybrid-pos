/**
 * Product Inventory, including Bulk Add.
 *
 * Two ways in, one definition of a product. The single Add Product dialog and
 * every row of the bulk grid render from Portal.ProductForm.FIELDS, validate
 * with Portal.ProductForm.validate and post Portal.ProductForm.toPayload — so
 * a rule lives in one place and cannot hold for one path and not the other.
 *
 * Bulk is the only genuinely new capability here. It is deliberately not a new
 * creation endpoint: every row goes through the same POST /api/products the
 * single form uses, one request per product, so bulk and single cannot drift
 * in what they actually write. That costs requests and buys the guarantee.
 *
 * Pagination: 20 products per page, server-side. Search is debounced and
 * also server-side. The combo picker uses a search bar that calls the API
 * with debouncing — no full product load.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var toast = Portal.toast;
  var Form = Portal.ProductForm;

  if (!Portal.initPage('products')) return;

  // ── Pagination state ──────────────────────────────────
  var productsState = {
    page: 1,
    limit: 20,
    search: '',
    category_id: '',
    total: 0,
    totalPages: 1,
  };

  var products = [];   // current page of products
  var categories = [];

  var host = document.getElementById('table-host');
  var paginationHost = document.getElementById('pagination-host');

  // ══════════════════════════════════════════════════════
  //  SHARED FIELD RENDERING
  // ══════════════════════════════════════════════════════

  function categoryOptions(selected) {
    return '<option value="">No category</option>' + categories.map(function (c) {
      var isSel = String(selected) === String(c.id) ? ' selected' : '';
      return '<option value="' + c.id + '"' + isSel + '>' + escapeHtml(c.name) + '</option>';
    }).join('');
  }

  function selectOptions(options, selected) {
    return options.map(function (o) {
      return '<option value="' + o.value + '"' +
        (o.value === selected ? ' selected' : '') + '>' + escapeHtml(o.label) + '</option>';
    }).join('');
  }

  function fieldControl(field, draft, compact) {
    return Form.fieldControl(field, draft, compact);
  }

  function injectCategoryOptions(container, draft) {
    var selects = container.querySelectorAll('select[data-field="category_id"]');
    for (var i = 0; i < selects.length; i++) {
      selects[i].innerHTML = categoryOptions(draft.category_id);
    }
  }

  function fieldBlock(field, draft) {
    var isStock = field.key === 'stock';
    var isTracked = draft.track_stock === 'true' || draft.track_stock === true;
    var labelHtml = escapeHtml(field.label);
    if (isStock && isTracked) {
      labelHtml += ' <span style="color:var(--red,#ef4444);">*</span>';
    } else if (field.required) {
      labelHtml += ' *';
    }

    var hintHtml = '';
    if (isStock) {
      hintHtml = '<span class="hint stock-hint">' +
        (isTracked ? 'Deducted automatically on every sale.' : 'Disabled — product has unlimited stock.') +
        '</span>';
    } else if (field.key === 'track_stock') {
      hintHtml = '<span class="hint">Toggle between unlimited and quantity tracking.</span>';
    }

    return (
      '<div class="field">' +
        '<label>' + labelHtml + '</label>' +
        fieldControl(field, draft, false) +
        hintHtml +
      '</div>'
    );
  }

  function updateStockFieldState(container, isTracked) {
    var stockInput = container.querySelector('input[data-field="stock"]');
    if (!stockInput) return;
    var stockField = stockInput.closest('.field');
    var stockLabel = stockField ? stockField.querySelector('label') : null;
    var hint = stockField ? stockField.querySelector('.stock-hint') : null;

    if (isTracked) {
      stockInput.disabled = false;
      stockInput.style.background = '';
      stockInput.style.cursor = '';
      stockInput.placeholder = '0';
      if (stockLabel) stockLabel.innerHTML = 'Stock Quantity <span style="color:var(--red,#ef4444);">*</span>';
      if (hint) {
        hint.textContent = 'Deducted automatically on every sale.';
      }
    } else {
      stockInput.disabled = true;
      stockInput.style.background = 'var(--bg-card, #f3f4f6)';
      stockInput.style.cursor = 'not-allowed';
      stockInput.placeholder = '∞ Unlimited';
      stockInput.value = '';
      if (stockLabel) stockLabel.textContent = 'Stock Quantity';
      if (hint) {
        hint.textContent = 'Disabled — product has unlimited stock.';
      }
    }
  }

  function servingScheduleHtml(draft, compact) {
    var selectedDays = Form.normalizeDaysList(draft.serving_days);
    var daysHtml = Form.WEEKDAYS.map(function (day) {
      var checked = selectedDays.indexOf(day) >= 0;
      return (
        '<label class="weekday-chip' + (checked ? ' checked' : '') + '">' +
          '<input type="checkbox" data-schedule-day="' + day + '"' + (checked ? ' checked' : '') + ' />' +
          '<span>' + day + '</span>' +
        '</label>'
      );
    }).join('');

    return (
      '<div class="schedule-panel' + (compact ? ' compact' : '') + '">' +
        '<div class="schedule-head">' +
          '<div>' +
            '<div class="schedule-title">Serving Schedule (Optional)</div>' +
            (!compact ? '<div class="schedule-sub">Restrict Dine-In &amp; Quick Sale visibility by date, time, weekday, and display sequence.</div>' : '') +
          '</div>' +
          '<button type="button" class="btn-link danger" data-act="clear-schedule">Remove</button>' +
        '</div>' +
        '<div class="schedule-grid">' +
          '<div class="field"><label>Start Date</label><input type="date" data-field="serving_start_date" value="' + escapeHtml(draft.serving_start_date || '') + '" /></div>' +
          '<div class="field"><label>End Date</label><input type="date" data-field="serving_end_date" value="' + escapeHtml(draft.serving_end_date || '') + '" /></div>' +
          '<div class="field"><label>Start Time</label><input type="time" data-field="serving_start_time" value="' + escapeHtml(draft.serving_start_time || '') + '" /></div>' +
          '<div class="field"><label>End Time</label><input type="time" data-field="serving_end_time" value="' + escapeHtml(draft.serving_end_time || '') + '" /></div>' +
          '<div class="field"><label>Sequence</label><input type="number" min="0" step="1" placeholder="e.g. 1" data-field="serving_sequence" value="' + escapeHtml(draft.serving_sequence === null || draft.serving_sequence === undefined ? '' : draft.serving_sequence) + '" /></div>' +
        '</div>' +
        '<div class="field" style="margin-bottom:0;">' +
          '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:6px;">' +
            '<label style="margin:0;">Serving Days</label>' +
            '<span class="schedule-day-actions">' +
              '<button type="button" class="btn-link" data-act="days-all">All Days</button>' +
              '<button type="button" class="btn-link" data-act="days-weekdays">Weekdays</button>' +
            '</span>' +
          '</div>' +
          '<div class="weekday-chips">' + daysHtml + '</div>' +
        '</div>' +
      '</div>'
    );
  }

  function clearScheduleOn(target) {
    target.serving_start_date = '';
    target.serving_end_date = '';
    target.serving_start_time = '';
    target.serving_end_time = '';
    target.serving_days = '';
    target.serving_sequence = '';
  }

  function applyScheduleDayToggle(container, target) {
    var checks = container.querySelectorAll('input[data-schedule-day]');
    var picked = [];
    for (var i = 0; i < checks.length; i++) {
      var chip = checks[i].closest('.weekday-chip');
      if (checks[i].checked) {
        picked.push(checks[i].getAttribute('data-schedule-day'));
        if (chip) chip.classList.add('checked');
      } else if (chip) {
        chip.classList.remove('checked');
      }
    }
    target.serving_days = Form.normalizeDaysList(picked).join(',');
  }

  function renderFields(container, draft) {
    var html = '';
    for (var i = 0; i < Form.FIELDS.length; i += 2) {
      var a = Form.FIELDS[i];
      var b = Form.FIELDS[i + 1];
      html += '<div class="field-row">' + fieldBlock(a, draft) +
        (b ? fieldBlock(b, draft) : '') + '</div>';
    }
    html += servingScheduleHtml(draft, false);
    container.innerHTML = html;
    injectCategoryOptions(container, draft);
    updateStockFieldState(container, draft.track_stock === 'true' || draft.track_stock === true);
  }

  function applyChange(target, into) {
    var key = target.getAttribute('data-field');
    if (!key) return;
    into[key] = target.value;
  }

  // ── Type-specific extras ──────────────────────────────

  function modifierRowsHtml(draft) {
    var rows = (draft.modifiers || []).map(function (m, index) {
      return (
        '<div class="mod-row" data-mod-index="' + index + '">' +
          '<input type="text" data-mod="name" placeholder="Extra cheese" value="' +
            escapeHtml(m.name || '') + '" />' +
          '<input type="number" step="0.01" min="0" data-mod="price" placeholder="0.00" value="' +
            escapeHtml(m.price === null || m.price === undefined ? '' : m.price) + '" />' +
          '<button type="button" class="btn-link danger" data-act="remove-mod">Remove</button>' +
        '</div>'
      );
    }).join('');

    return (
      '<div class="extras-block">' +
        '<label>Modifiers *</label>' +
        '<span class="hint">Each extra a customer can add, with the price it adds. ' +
          'At least one is required for a modifier product.</span>' +
        '<div class="mod-rows">' + rows + '</div>' +
        '<button type="button" class="btn btn-secondary btn-small" data-act="add-mod">Add Modifier</button>' +
      '</div>'
    );
  }

  // ── Combo Picker: server-side search ─────────────────
  // State: selected items stored as { id, name, price, category_name }
  // so chips can be rendered without a second lookup.

  var comboSearchTimer = null;
  var comboSearchResults = [];    // last API result

  function comboPickerHtml(draft) {
    var selectedItems = draft._combo_items || [];   // [{id,name,price,category_name}]
    var selectedIds = selectedItems.map(function (i) { return i.id; });

    var chipsHtml;
    if (selectedItems.length === 0) {
      chipsHtml = '<span class="combo-chips-empty">No items selected yet.</span>';
    } else {
      chipsHtml = selectedItems.map(function (item) {
        return (
          '<span class="combo-chip">' +
            '<span class="combo-chip-name">' + escapeHtml(item.name) + '</span>' +
            '<button type="button" class="combo-chip-remove" data-combo-remove="' + item.id + '" title="Remove">×</button>' +
          '</span>'
        );
      }).join('');
    }

    var resultsHtml = '<div class="combo-search-state">Type to search for products to add.</div>';

    return (
      '<div class="extras-block combo-picker-v2">' +
        '<label>Combo items *</label>' +
        '<span class="hint">Search and select the products inside this bundle. At least one is required.</span>' +
        '<div class="combo-selected-chips" id="combo-chips">' + chipsHtml + '</div>' +
        '<div class="combo-search-wrap">' +
          '<input type="text" class="combo-search-input" id="combo-search-input" placeholder="Search non-combo products to add…" autocomplete="off" />' +
        '</div>' +
        '<div class="combo-search-results" id="combo-search-results">' + resultsHtml + '</div>' +
      '</div>'
    );
  }

  function renderTypeExtras(container, draft) {
    if (draft.product_type === 'modifier') {
      container.innerHTML = modifierRowsHtml(draft);
    } else if (draft.product_type === 'combo') {
      container.innerHTML = comboPickerHtml(draft);
      wireComboSearch(container, draft);
    } else {
      container.innerHTML = '';
    }
  }

  /** Wire the combo picker search input inside `container` to the given draft. */
  function wireComboSearch(container, draft) {
    var searchInput = container.querySelector('#combo-search-input');
    var resultsEl = container.querySelector('#combo-search-results');
    var chipsEl = container.querySelector('#combo-chips');

    if (!searchInput) return;

    // Chip remove — delegated on the chips container
    if (chipsEl) {
      chipsEl.addEventListener('click', function (event) {
        var removeId = event.target.getAttribute('data-combo-remove');
        if (removeId === null) return;
        var id = parseInt(removeId, 10);
        draft.combo_item_ids = (draft.combo_item_ids || []).filter(function (i) { return i !== id; });
        draft._combo_items = (draft._combo_items || []).filter(function (i) { return i.id !== id; });
        refreshComboChips(chipsEl, draft);
        refreshComboResults(resultsEl, draft, comboSearchResults);
      });
    }

    searchInput.addEventListener('input', function () {
      clearTimeout(comboSearchTimer);
      var query = searchInput.value.trim();
      if (!query) {
        resultsEl.innerHTML = '<div class="combo-search-state">Type to search for products to add.</div>';
        comboSearchResults = [];
        return;
      }
      resultsEl.innerHTML = '<div class="combo-search-state">Searching…</div>';
      comboSearchTimer = setTimeout(function () {
        Api.get('/api/products?page=1&limit=20&product_type_not=combo&search=' + encodeURIComponent(query))
          .then(function (payload) {
            comboSearchResults = payload.products || [];
            refreshComboResults(resultsEl, draft, comboSearchResults);
          })
          .catch(function (err) {
            resultsEl.innerHTML = '<div class="combo-search-state">Could not load results: ' + escapeHtml(err.message) + '</div>';
          });
      }, 250);
    });
  }

  function refreshComboChips(chipsEl, draft) {
    var selectedItems = draft._combo_items || [];
    if (selectedItems.length === 0) {
      chipsEl.innerHTML = '<span class="combo-chips-empty">No items selected yet.</span>';
      return;
    }
    chipsEl.innerHTML = selectedItems.map(function (item) {
      return (
        '<span class="combo-chip">' +
          '<span class="combo-chip-name">' + escapeHtml(item.name) + '</span>' +
          '<button type="button" class="combo-chip-remove" data-combo-remove="' + item.id + '" title="Remove">×</button>' +
        '</span>'
      );
    }).join('');
  }

  function refreshComboResults(resultsEl, draft, results) {
    if (results.length === 0) {
      resultsEl.innerHTML = '<div class="combo-search-state">No matching products found.</div>';
      return;
    }
    var selectedIds = (draft.combo_item_ids || []);
    resultsEl.innerHTML = results.map(function (p) {
      var isSelected = selectedIds.indexOf(p.id) >= 0;
      return (
        '<div class="combo-result-item' + (isSelected ? ' selected' : '') + '" data-combo-id="' + p.id + '">' +
          '<div class="combo-result-info">' +
            '<div class="combo-result-name">' + escapeHtml(p.name) + '</div>' +
            '<div class="combo-result-meta">' +
              (p.category_name ? escapeHtml(p.category_name) + ' · ' : '') +
              escapeHtml(p.product_type || 'normal') +
            '</div>' +
          '</div>' +
          '<div class="combo-result-price">' + Number(p.price || 0).toFixed(2) + '</div>' +
          '<button type="button" class="combo-result-action' + (isSelected ? ' added' : '') + '" ' +
            'data-combo-toggle="' + p.id + '" ' +
            'data-combo-name="' + escapeHtml(p.name) + '" ' +
            'data-combo-price="' + Number(p.price || 0).toFixed(2) + '" ' +
            'data-combo-cat="' + escapeHtml(p.category_name || '') + '"' +
            (isSelected ? ' disabled' : '') + '>' +
            (isSelected ? 'Added' : 'Add') +
          '</button>' +
        '</div>'
      );
    }).join('');

    // Wire add buttons
    resultsEl.querySelectorAll('[data-combo-toggle]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = parseInt(btn.getAttribute('data-combo-toggle'), 10);
        var name = btn.getAttribute('data-combo-name');
        var price = parseFloat(btn.getAttribute('data-combo-price')) || 0;
        var catName = btn.getAttribute('data-combo-cat');

        if ((draft.combo_item_ids || []).indexOf(id) >= 0) return;
        draft.combo_item_ids = draft.combo_item_ids || [];
        draft.combo_item_ids.push(id);
        draft._combo_items = draft._combo_items || [];
        draft._combo_items.push({ id: id, name: name, price: price, category_name: catName });

        // Update chips and result styles
        var chipsEl = document.querySelector('#combo-chips');
        if (chipsEl) refreshComboChips(chipsEl, draft);
        refreshComboResults(resultsEl, draft, comboSearchResults);
      });
    });
  }

  function typePickerHtml(selected) {
    return Form.PRODUCT_TYPES.map(function (t) {
      return (
        '<button type="button" class="type-option' + (t.value === selected ? ' on' : '') +
          '" data-type="' + t.value + '">' +
          '<span class="type-name">' + escapeHtml(t.label) + '</span>' +
          '<span class="type-hint">' + escapeHtml(t.hint) + '</span>' +
        '</button>'
      );
    }).join('');
  }

  // ══════════════════════════════════════════════════════
  //  LIST & PAGINATION
  // ══════════════════════════════════════════════════════

  function typeBadge(type) {
    var cls = type === 'combo' ? 'badge-primary'
      : type === 'modifier' ? 'badge-sub' : 'badge-inactive';
    var label = type === 'combo' ? 'Combo'
      : type === 'modifier' ? 'Modifier' : 'Normal';
    return '<span class="badge ' + cls + '">' + label + '</span>';
  }

  function renderStats(stats) {
    if (stats) {
      document.getElementById('stat-total').textContent = stats.totalProducts || 0;
      document.getElementById('stat-normal').textContent =
        (stats.totalProducts || 0) - (stats.comboCount || 0) - (stats.modifierCount || 0);
      document.getElementById('stat-combo').textContent = stats.comboCount || 0;
      document.getElementById('stat-modifier').textContent = stats.modifierCount || 0;
    }
  }

  function categoryName(id) {
    var match = categories.filter(function (c) { return c.id === id; })[0];
    return match ? match.name : '—';
  }

  function renderTable() {
    if (productsState.total === 0 && !productsState.search) {
      host.innerHTML =
        '<div class="state"><h4>No products yet</h4>' +
        '<p>Add a product, or use Bulk Add to enter many at once.</p></div>';
      paginationHost.innerHTML = '';
      return;
    }

    if (products.length === 0) {
      host.innerHTML = '<div class="state"><h4>No matches</h4><p>Nothing matches that search.</p></div>';
      paginationHost.innerHTML = '';
      return;
    }

    host.innerHTML =
      '<div class="table-wrap"><table><thead><tr>' +
        '<th>Product</th><th>Type</th><th>Category</th><th>Price</th>' +
        '<th>Stock</th><th>Availability</th><th>Status</th><th class="actions-col">Actions</th>' +
      '</tr></thead><tbody>' +
      products.map(function (p) {
        var outOfStock = p.stock_status === 'OutOfStock';
        var isTracked = p.track_stock === true || p.track_stock === 1 || p.track_stock === '1' || p.track_stock === 'true';
        var stockBadge = '';
        if (isTracked) {
          var stockQty = p.stock !== null && p.stock !== undefined ? parseInt(p.stock, 10) : 0;
          if (stockQty <= 0 || outOfStock) {
            stockBadge = '<span class="badge badge-admin">0 in stock</span>';
          } else if (stockQty <= 5) {
            stockBadge = '<span class="badge badge-admin" style="background:#fef3c7;color:#b45309;border-color:#fde68a;">' + stockQty + ' left (low)</span>';
          } else {
            stockBadge = '<span class="badge badge-active">' + stockQty + ' in stock</span>';
          }
        } else {
          stockBadge = '<span class="badge badge-staff" style="background:#f3f4f6;color:#6b7280;border:1px solid #e5e7eb;">∞ Unlimited</span>';
        }
        var imgHtml = p.image_url
          ? '<img src="' + escapeHtml(Form.normalizeImageUrl(p.image_url)) + '" class="table-product-thumb" alt="" onerror="this.style.display=\'none\'" style="width:34px;height:34px;border-radius:6px;object-fit:cover;border:1px solid var(--border-soft);flex-shrink:0;" />'
          : '<div class="table-product-thumb-placeholder" style="width:34px;height:34px;border-radius:6px;background:var(--bg-card,#f3f4f6);display:inline-flex;align-items:center;justify-content:center;border:1px solid var(--border-soft,#e5e7eb);flex-shrink:0;color:var(--text-light,#9ca3af);"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2" ry="2"/><circle cx="8.5" cy="8.5" r="1.5"/><polyline points="21 15 16 10 5 21"/></svg></div>';
        var rowClass = p.product_type === 'combo' ? 'row-combo' : p.product_type === 'modifier' ? 'row-modifier' : '';
        var rowStyle = p.product_type === 'combo'
          ? 'background:#fffbeb;border-left:4px solid #f59e0b;'
          : p.product_type === 'modifier'
            ? 'background:#faf5ff;border-left:4px solid #8b5cf6;'
            : '';
        return '<tr class="' + rowClass + '" style="' + rowStyle + '">' +
          '<td>' +
            '<div style="display:flex;align-items:center;gap:10px;">' +
              imgHtml +
              '<div>' +
                '<div class="cell-strong">' + escapeHtml(p.name) + '</div>' +
                (p.sku ? '<div class="cell-sub">' + escapeHtml(p.sku) + '</div>' : '') +
              '</div>' +
            '</div>' +
          '</td>' +
          '<td>' + typeBadge(p.product_type || 'normal') + '</td>' +
          '<td>' + escapeHtml(p.category_name || categoryName(p.category_id)) + '</td>' +
          '<td>' + Number(p.price || 0).toFixed(2) + '</td>' +
          '<td>' + stockBadge + '</td>' +
          '<td><span class="badge ' + (outOfStock ? 'badge-admin' : 'badge-active') + '">' +
            (outOfStock ? 'Out of Stock' : 'In Stock') + '</span></td>' +
          '<td><span class="badge ' + (p.status === 'Inactive' ? 'badge-inactive' : 'badge-active') +
            '"><span class="dot"></span>' + (p.status === 'Inactive' ? 'Inactive' : 'Active') +
            '</span></td>' +
          '<td class="actions-col"><div class="row-actions">' +
            '<button class="btn-link edit" data-act="edit" data-id="' + p.id + '">Edit</button>' +
            '<button class="btn-link danger" data-act="delete" data-id="' + p.id + '">Delete</button>' +
          '</div></td>' +
        '</tr>';
      }).join('') +
      '</tbody></table></div>';

    renderPagination();
  }

  /**
   * Renders pagination controls into paginationHost.
   * Shows: Prev | page numbers | Next, and "Showing X–Y of Z products".
   */
  function renderPagination() {
    var total = productsState.total;
    var page = productsState.page;
    var limit = productsState.limit;
    var totalPages = productsState.totalPages;

    if (totalPages <= 1) {
      paginationHost.innerHTML = '';
      return;
    }

    var from = (page - 1) * limit + 1;
    var to = Math.min(page * limit, total);

    var btns = '';
    // Previous button
    btns += '<button class="pagination-btn" data-page="' + (page - 1) + '"' +
      (page <= 1 ? ' disabled' : '') + '>&#8592; Prev</button>';

    // Page number buttons (smart window)
    var pages = pageWindow(page, totalPages);
    var prev = null;
    pages.forEach(function (p) {
      if (prev !== null && p - prev > 1) {
        btns += '<span class="pagination-ellipsis">…</span>';
      }
      btns += '<button class="pagination-btn' + (p === page ? ' active' : '') + '" data-page="' + p + '">' + p + '</button>';
      prev = p;
    });

    // Next button
    btns += '<button class="pagination-btn" data-page="' + (page + 1) + '"' +
      (page >= totalPages ? ' disabled' : '') + '>Next &#8594;</button>';

    paginationHost.innerHTML =
      '<div class="pagination-wrap">' +
        '<span class="pagination-info">Showing ' + from + '–' + to + ' of ' + total + ' products</span>' +
        '<div class="pagination-controls">' + btns + '</div>' +
      '</div>';

    paginationHost.querySelectorAll('[data-page]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        if (btn.disabled) return;
        var p = parseInt(btn.getAttribute('data-page'), 10);
        if (p < 1 || p > totalPages) return;
        productsState.page = p;
        load();
      });
    });
  }

  /** Returns a compact set of page numbers around `current`. */
  function pageWindow(current, total) {
    var pages = [];
    var delta = 2;
    for (var p = 1; p <= total; p++) {
      if (p === 1 || p === total || (p >= current - delta && p <= current + delta)) {
        pages.push(p);
      }
    }
    return pages;
  }

  var searchDebounce = null;

  function syncCategoryFilterDropdown(allCats) {
    var selectEl = document.getElementById('category-filter');
    if (!selectEl) return;
    var currentVal = productsState.category_id || '';
    var optionsHtml = '<option value="">All Categories</option>' + (allCats || []).map(function (c) {
      var isSel = String(currentVal) === String(c.id) ? ' selected' : '';
      var countSuffix = c.product_count !== undefined ? ' (' + c.product_count + ')' : '';
      return '<option value="' + c.id + '"' + isSel + '>' + escapeHtml(c.name) + countSuffix + '</option>';
    }).join('');
    selectEl.innerHTML = optionsHtml;

    var badgeEl = document.getElementById('selected-category-badge');
    if (badgeEl) {
      if (currentVal) {
        var matched = (allCats || []).filter(function (c) { return String(c.id) === String(currentVal); })[0];
        badgeEl.textContent = matched ? matched.name : 'Category #' + currentVal;
        badgeEl.style.display = 'inline-block';
      } else {
        badgeEl.style.display = 'none';
      }
    }
  }

  function load() {
    host.innerHTML = '<div class="state"><div class="spinner"></div><p>Loading products…</p></div>';
    paginationHost.innerHTML = '';

    var catParam = productsState.category_id ? encodeURIComponent(productsState.category_id) : 'all';
    var url = '/api/category-products?category_id=' + catParam + '&page=' + productsState.page + '&limit=' + productsState.limit;
    if (productsState.search) url += '&search=' + encodeURIComponent(productsState.search);

    return Api.get(url)
      .then(function (result) {
        categories = result.categories || [];
        products = result.products || [];
        var pagination = result.pagination || {};
        productsState.total = pagination.total || 0;
        productsState.totalPages = pagination.totalPages || 1;

        syncCategoryFilterDropdown(categories);
        if (document.getElementById('product-fields') && document.getElementById('product-modal')?.classList.contains('open')) {
          injectCategoryOptions(document.getElementById('product-fields'), draft);
        }

        // Update stats
        var apiStats = result.stats || {};
        document.getElementById('stat-total').textContent = apiStats.totalProducts || pagination.total || 0;
        document.getElementById('stat-normal').textContent = '…';
        document.getElementById('stat-combo').textContent = '…';
        document.getElementById('stat-modifier').textContent = '…';

        // Fetch type counts separately (lightweight queries)
        Promise.all([
          Api.get('/api/products?page=1&limit=1&product_type=normal'),
          Api.get('/api/products?page=1&limit=1&product_type=combo'),
          Api.get('/api/products?page=1&limit=1&product_type=modifier'),
        ]).then(function (counts) {
          document.getElementById('stat-normal').textContent = counts[0].pagination ? counts[0].pagination.total : '—';
          document.getElementById('stat-combo').textContent = counts[1].pagination ? counts[1].pagination.total : '—';
          document.getElementById('stat-modifier').textContent = counts[2].pagination ? counts[2].pagination.total : '—';
        }).catch(function () {});

        renderTable();
      })
      .catch(function (error) {
        host.innerHTML = '<div class="state"><h4>Could not load products</h4><p>' +
          escapeHtml(error.message) + '</p></div>';
      });
  }

  // ══════════════════════════════════════════════════════
  //  SINGLE ADD / EDIT
  // ══════════════════════════════════════════════════════

  var draft = Form.emptyProduct('normal');
  var editingId = null;

  var modalAlert = document.getElementById('modal-alert');
  var fieldsHost = document.getElementById('product-fields');
  var extrasHost = document.getElementById('type-extras');
  var typePicker = document.getElementById('type-picker');

  function showModalAlert(message) {
    modalAlert.innerHTML = message;
    modalAlert.className = 'alert alert-error show';
  }

  function clearModalAlert() {
    modalAlert.className = 'alert alert-error';
  }

  function redrawModal() {
    typePicker.innerHTML = typePickerHtml(draft.product_type);
    renderFields(fieldsHost, draft);
    renderTypeExtras(extrasHost, draft);
  }

  function openProductModal(product) {
    editingId = product ? product.id : null;
    draft = product ? Form.fromApi(product) : Form.emptyProduct('normal');

    // Initialise _combo_items from the combo_items array (edit path)
    if (product && product.combo_items) {
      draft._combo_items = product.combo_items.map(function (ci) {
        return { id: ci.id, name: ci.name, price: ci.price, category_name: ci.category_name || '' };
      });
      draft.combo_item_ids = draft._combo_items.map(function (ci) { return ci.id; });
    } else {
      draft._combo_items = [];
    }

    document.getElementById('modal-title').textContent =
      product ? 'Edit Product' : 'Add Product';
    document.getElementById('modal-save').textContent =
      product ? 'Save Changes' : 'Save Product';

    comboSearchResults = [];
    clearModalAlert();
    redrawModal();
    Portal.openModal('product-modal');
  }

  function closeProductModal() {
    Portal.closeModal('product-modal');
    editingId = null;
  }

  typePicker.addEventListener('click', function (event) {
    var button = event.target.closest('[data-type]');
    if (!button) return;
    draft.product_type = button.getAttribute('data-type');
    if (draft.product_type === 'combo') {
      draft._combo_items = draft._combo_items || [];
      draft.combo_item_ids = draft.combo_item_ids || [];
    }
    comboSearchResults = [];
    redrawModal();
  });

  fieldsHost.addEventListener('change', function (event) {
    if (event.target.getAttribute('data-role') === 'image-file') {
      handleImagePick(event.target, draft);
      return;
    }
    if (event.target.hasAttribute('data-schedule-day')) {
      applyScheduleDayToggle(fieldsHost, draft);
      return;
    }
    applyChange(event.target, draft);
    if (event.target.getAttribute('data-field') === 'track_stock') {
      updateStockFieldState(fieldsHost, draft.track_stock === 'true' || draft.track_stock === true);
    }
  });
  fieldsHost.addEventListener('input', function (event) {
    if (event.target.getAttribute('data-role') === 'image-file') return;
    if (event.target.hasAttribute('data-schedule-day')) return;
    applyChange(event.target, draft);
  });
  fieldsHost.addEventListener('click', function (event) {
    var act = event.target.getAttribute('data-act');
    if (act === 'clear-schedule') {
      clearScheduleOn(draft);
      renderFields(fieldsHost, draft);
    } else if (act === 'days-all') {
      draft.serving_days = Form.WEEKDAYS.join(',');
      renderFields(fieldsHost, draft);
    } else if (act === 'days-weekdays') {
      draft.serving_days = 'Mon,Tue,Wed,Thu,Fri';
      renderFields(fieldsHost, draft);
    }
  });

  extrasHost.addEventListener('click', function (event) {
    var act = event.target.getAttribute('data-act');
    if (act === 'add-mod') {
      draft.modifiers.push({ name: '', price: '' });
      renderTypeExtras(extrasHost, draft);
    } else if (act === 'remove-mod') {
      var row = event.target.closest('[data-mod-index]');
      draft.modifiers.splice(parseInt(row.getAttribute('data-mod-index'), 10), 1);
      renderTypeExtras(extrasHost, draft);
    }
  });

  extrasHost.addEventListener('input', function (event) {
    var modKey = event.target.getAttribute('data-mod');
    if (modKey) {
      var row = event.target.closest('[data-mod-index]');
      draft.modifiers[parseInt(row.getAttribute('data-mod-index'), 10)][modKey] = event.target.value;
    }
  });

  /**
   * Handles an image file pick in the single-product dialog or a bulk row.
   *
   * Two things happen in sequence:
   *   1. A local FileReader preview is shown immediately — no network wait.
   *   2. The file is uploaded; draft._uploading is incremented so the submit
   *      handler knows not to save yet. Once the server responds the preview
   *      is updated to the permanent URL and _uploading is decremented.
   */
  function handleImagePick(input, target) {
    var file = input.files && input.files[0];
    if (!file) return;

    // Walk up to find the closest .field or .bulk-cell container
    var fieldWrap = input.closest('.bulk-cell') || input.closest('.field') || null;
    if (!fieldWrap) fieldWrap = input.parentNode;

    var state = fieldWrap.querySelector('[data-role="image-state"]');
    var wrap  = fieldWrap.querySelector('[data-role="image-preview-wrap"]');
    var img   = fieldWrap.querySelector('[data-role="image-preview"]');

    // ── Step 1: instant local preview via FileReader ──
    if (img && wrap) {
      var reader = new FileReader();
      reader.onload = function (e) {
        img.src = e.target.result;
        wrap.classList.add('show');
      };
      reader.readAsDataURL(file);
    }

    if (state) state.textContent = 'Uploading…';
    if (fieldWrap) fieldWrap.classList.add('image-upload-busy');

    // ── Step 2: track in-flight upload, block premature save ──
    target._uploading = (target._uploading || 0) + 1;

    Form.uploadImage(file)
      .then(function (url) {
        target.image_url = url;
        if (state) state.textContent = 'Uploaded';
        // Update preview src to the permanent server URL
        if (img) img.src = url;
      })
      .catch(function (error) {
        target.image_url = '';
        if (state) state.textContent = 'Upload failed';
        if (img && wrap) { img.src = ''; wrap.classList.remove('show'); }
        toast(error.message, 'error');
      })
      .finally(function () {
        target._uploading = Math.max(0, (target._uploading || 1) - 1);
        if (fieldWrap) fieldWrap.classList.remove('image-upload-busy');
      });
  }

  document.getElementById('product-form').addEventListener('submit', function (event) {
    event.preventDefault();
    clearModalAlert();

    var errors = Form.validate(draft);
    if (errors.length > 0) {
      showModalAlert(errors.map(escapeHtml).join('<br />'));
      return;
    }

    var saveBtn = document.getElementById('modal-save');
    saveBtn.disabled = true;
    saveBtn.textContent = 'Saving…';

    var body = Form.toPayload(draft);
    var request = editingId
      ? Api.put('/api/products/' + editingId, body)
      : Api.post('/api/products', body);

    request
      .then(function () {
        toast(editingId ? 'Product updated.' : 'Product created.');
        closeProductModal();
        return load();
      })
      .catch(function (error) {
        showModalAlert(escapeHtml(error.message));
      })
      .finally(function () {
        saveBtn.disabled = false;
        saveBtn.textContent = editingId ? 'Save Changes' : 'Save Product';
      });
  });

  // ══════════════════════════════════════════════════════
  //  BULK ADD
  // ══════════════════════════════════════════════════════

  /**
   * How many products are posted at once.
   *
   * Small on purpose. Five hundred rows fired in parallel would open five
   * hundred sockets and give the connection pool behind /api/products a burst
   * it has no reason to absorb; in batches the upload takes longer and finishes.
   */
  var BATCH_SIZE = 5;

  var bulkType = 'normal';
  var bulkRows = [];
  var bulkUploading = false;

  var bulkRowsHost = document.getElementById('bulk-rows');
  var bulkAlert = document.getElementById('bulk-alert');
  var bulkResults = document.getElementById('bulk-results');
  var bulkProgress = document.getElementById('bulk-progress');

  // Bulk Validation Modal elements
  var bulkValidationModal = document.getElementById('bulk-validation-modal');
  var bulkValidationTitle = document.getElementById('bulk-validation-title');
  var bulkValidationList = document.getElementById('bulk-validation-list');
  var bulkValidationClose = document.getElementById('bulk-validation-close');
  var bulkValidationOk = document.getElementById('bulk-validation-ok');

  function showBulkAlert(message) {
    bulkAlert.innerHTML = message;
    bulkAlert.className = 'alert alert-error show';
  }

  function clearBulkAlert() {
    bulkAlert.className = 'alert alert-error';
  }

  /**
   * Opens the bulk validation error popup modal with row-by-row error details.
   */
  function showBulkValidationPopup(problems) {
    bulkValidationTitle.textContent = 'Validation Errors (' + problems.length +
      (problems.length === 1 ? ' row' : ' rows') + ')';

    if (problems.length === 0) {
      bulkValidationList.innerHTML = '<div class="validation-modal-empty">No errors found.</div>';
    } else {
      bulkValidationList.innerHTML = problems.slice(0, 50).map(function (p) {
        return (
          '<div class="validation-modal-item">' +
            '<div class="validation-modal-row-label">Row ' + (p.index + 1) + '</div>' +
            '<div class="validation-modal-errors">' +
              p.errors.map(escapeHtml).join('<br>') +
            '</div>' +
          '</div>'
        );
      }).join('') +
      (problems.length > 50
        ? '<div class="validation-modal-item"><div class="validation-modal-errors">…and ' +
          (problems.length - 50) + ' more rows with errors.</div></div>'
        : '');
    }

    Portal.openModal('bulk-validation-modal');
  }

  function closeBulkValidationModal() {
    Portal.closeModal('bulk-validation-modal');
  }

  bulkValidationClose.addEventListener('click', closeBulkValidationModal);
  bulkValidationOk.addEventListener('click', closeBulkValidationModal);
  bulkValidationModal.addEventListener('click', function (event) {
    if (event.target === bulkValidationModal) closeBulkValidationModal();
  });

  /** The compact field set for one bulk row — same fields, laid out for a grid. */
  function bulkRowHtml(row, index) {
    var cells = Form.FIELDS.map(function (field) {
      return (
        '<div class="bulk-cell">' +
          '<label>' + escapeHtml(field.label) + (field.required ? ' *' : '') + '</label>' +
          fieldControl(field, row, true) +
        '</div>'
      );
    }).join('');

    var extras = '';
    if (bulkType === 'modifier') extras = modifierRowsHtml(row);
    // Combo in bulk: simple text note — combo picker needs API access which
    // is not well-suited to inline bulk rows. Users can add combo products
    // individually via the single-product dialog.
    if (bulkType === 'combo') extras =
      '<div class="extras-block"><span class="hint">Combo item selection is available in the single Add Product dialog. ' +
      'Bulk add creates the combo shell; edit it afterwards to add its items.</span></div>';

    return (
      '<div class="bulk-row" data-row="' + index + '">' +
        '<div class="bulk-row-head">' +
          '<span class="bulk-row-no">Row ' + (index + 1) + '</span>' +
          '<div class="bulk-row-actions">' +
            '<button type="button" class="btn-link" data-act="duplicate-row">Duplicate</button>' +
            '<button type="button" class="btn-link danger" data-act="remove-row">Remove</button>' +
          '</div>' +
        '</div>' +
        '<div class="bulk-grid">' + cells + '</div>' +
        servingScheduleHtml(row, true) +
        (extras ? '<div class="bulk-extras">' + extras + '</div>' : '') +
        '<div class="bulk-row-status" data-role="row-status"></div>' +
      '</div>'
    );
  }

  function renderBulkRows() {
    bulkRowsHost.innerHTML = bulkRows.map(bulkRowHtml).join('');
    document.getElementById('bulk-count').textContent =
      bulkRows.length + (bulkRows.length === 1 ? ' row' : ' rows');

    // Wire image inputs in bulk rows after render
    bulkRowsHost.querySelectorAll('input[data-role="image-file"]').forEach(function (input) {
      input.addEventListener('change', function () {
        var rowNode = input.closest('[data-row]');
        if (!rowNode) return;
        var rowIndex = parseInt(rowNode.getAttribute('data-row'), 10);
        var row = bulkRows[rowIndex];
        if (row) handleImagePick(input, row);
      });
    });

    // Inject category options and stock field state for bulk rows
    bulkRows.forEach(function (row, index) {
      var rowNode = bulkRowsHost.querySelector('[data-row="' + index + '"]');
      if (rowNode) {
        injectCategoryOptions(rowNode, row);
        var isTracked = row.track_stock === 'true' || row.track_stock === true;
        var stockInput = rowNode.querySelector('input[data-field="stock"]');
        if (stockInput) {
          stockInput.disabled = !isTracked;
          if (!isTracked) {
            stockInput.style.background = 'var(--bg-card, #f3f4f6)';
            stockInput.style.cursor = 'not-allowed';
            stockInput.placeholder = '∞ Unlimited';
          } else {
            stockInput.style.background = '';
            stockInput.style.cursor = '';
            stockInput.placeholder = '0';
          }
        }
      }
    });
  }

  function addBulkRows(count) {
    for (var i = 0; i < count; i++) {
      bulkRows.push(Form.emptyProduct(bulkType));
    }
    renderBulkRows();
    bulkRowsHost.scrollTop = bulkRowsHost.scrollHeight;
  }

  /** Deep enough copy that editing the duplicate cannot alter its source. */
  function cloneRow(row) {
    var copy = {};
    Object.keys(row).forEach(function (key) { copy[key] = row[key]; });
    copy.modifiers = (row.modifiers || []).map(function (m) {
      return { name: m.name, price: m.price };
    });
    copy.combo_item_ids = (row.combo_item_ids || []).slice();
    return copy;
  }

  function openBulkGrid(type) {
    bulkType = type;
    bulkRows = [];
    bulkUploading = false;

    var label = Form.PRODUCT_TYPES.filter(function (t) { return t.value === type; })[0];
    document.getElementById('bulk-title').textContent =
      'Bulk Add · ' + (label ? label.label : type);

    clearBulkAlert();
    bulkResults.innerHTML = '';
    bulkProgress.classList.remove('show');
    document.getElementById('bulk-upload').disabled = false;

    addBulkRows(3);
    Portal.closeModal('bulk-type-modal');
    Portal.openModal('bulk-modal');
  }

  // ── Row wiring ────────────────────────────────────────

  function rowFor(target) {
    var node = target.closest('[data-row]');
    if (!node) return null;
    return { index: parseInt(node.getAttribute('data-row'), 10), node: node };
  }

  bulkRowsHost.addEventListener('input', function (event) {
    var found = rowFor(event.target);
    if (!found) return;
    var row = bulkRows[found.index];

    var modKey = event.target.getAttribute('data-mod');
    if (modKey) {
      var modRow = event.target.closest('[data-mod-index]');
      row.modifiers[parseInt(modRow.getAttribute('data-mod-index'), 10)][modKey] = event.target.value;
      return;
    }

    if (event.target.getAttribute('data-role') === 'image-file') return;
    if (event.target.hasAttribute('data-schedule-day')) return;
    applyChange(event.target, row);
  });

  bulkRowsHost.addEventListener('change', function (event) {
    var found = rowFor(event.target);
    if (!found) return;
    var row = bulkRows[found.index];

    if (event.target.getAttribute('data-role') === 'image-file') {
      // Handled by explicit listeners added in renderBulkRows()
      return;
    }
    if (event.target.hasAttribute('data-schedule-day')) {
      applyScheduleDayToggle(found.node, row);
      return;
    }

    if (!event.target.getAttribute('data-mod')) applyChange(event.target, row);

    if (event.target.getAttribute('data-field') === 'track_stock') {
      var isTracked = event.target.value === 'true';
      var stockInput = found.node.querySelector('input[data-field="stock"]');
      if (stockInput) {
        stockInput.disabled = !isTracked;
        if (!isTracked) {
          stockInput.style.background = 'var(--bg-card, #f3f4f6)';
          stockInput.style.cursor = 'not-allowed';
          stockInput.placeholder = '∞ Unlimited';
          stockInput.value = '';
          row.stock = '';
        } else {
          stockInput.style.background = '';
          stockInput.style.cursor = '';
          stockInput.placeholder = '0';
          if (!row.stock) {
            stockInput.value = '0';
            row.stock = '0';
          }
        }
      }
    }
  });

  bulkRowsHost.addEventListener('click', function (event) {
    var act = event.target.getAttribute('data-act');
    if (!act) return;
    var found = rowFor(event.target);
    if (!found) return;
    var row = bulkRows[found.index];

    if (act === 'remove-row') {
      bulkRows.splice(found.index, 1);
      renderBulkRows();
    } else if (act === 'duplicate-row') {
      bulkRows.splice(found.index + 1, 0, cloneRow(row));
      renderBulkRows();
    } else if (act === 'clear-schedule') {
      clearScheduleOn(row);
      renderBulkRows();
    } else if (act === 'days-all') {
      row.serving_days = Form.WEEKDAYS.join(',');
      renderBulkRows();
    } else if (act === 'days-weekdays') {
      row.serving_days = 'Mon,Tue,Wed,Thu,Fri';
      renderBulkRows();
    } else if (act === 'add-mod') {
      row.modifiers.push({ name: '', price: '' });
      renderBulkRows();
    } else if (act === 'remove-mod') {
      var modRow = event.target.closest('[data-mod-index]');
      row.modifiers.splice(parseInt(modRow.getAttribute('data-mod-index'), 10), 1);
      renderBulkRows();
    }
  });

  // ── Upload ────────────────────────────────────────────

  function markRow(index, state, message) {
    var node = bulkRowsHost.querySelector('[data-row="' + index + '"]');
    if (!node) return;
    node.classList.remove('row-ok', 'row-bad');
    node.classList.add(state === 'ok' ? 'row-ok' : 'row-bad');
    var status = node.querySelector('[data-role="row-status"]');
    if (status) {
      status.textContent = message;
      status.className = 'bulk-row-status ' + (state === 'ok' ? 'ok' : 'bad');
    }
  }

  function setProgress(done, total) {
    bulkProgress.classList.add('show');
    document.getElementById('bulk-progress-count').textContent = done + ' of ' + total;
    document.getElementById('bulk-progress-fill').style.width =
      (total === 0 ? 0 : Math.round((done / total) * 100)) + '%';
  }

  /**
   * Validates every row before a single one is sent.
   *
   * All of them, not the first failure: someone who has typed 500 rows should
   * get one list of what to fix, not 500 round trips discovering them one at a
   * time. Nothing is uploaded until the whole grid is clean.
   */
  function validateAll() {
    var problems = [];
    bulkRows.forEach(function (row, index) {
      var errors = Form.validate(row);
      if (errors.length > 0) {
        problems.push({ index: index, errors: errors });
        markRow(index, 'bad', errors.join(' '));
      }
    });
    return problems;
  }

  function uploadAll() {
    if (bulkUploading) return;

    clearBulkAlert();
    bulkResults.innerHTML = '';

    if (bulkRows.length === 0) {
      showBulkAlert('Add at least one row before uploading.');
      return;
    }

    // Check if any images are still uploading
    var stillUploading = bulkRows.some(function (row) { return (row._uploading || 0) > 0; });
    if (stillUploading) {
      showBulkAlert('One or more images are still uploading. Please wait before saving.');
      return;
    }

    var problems = validateAll();
    if (problems.length > 0) {
      // Show the popup dialog instead of an inline alert
      showBulkValidationPopup(problems);
      return;
    }

    bulkUploading = true;
    document.getElementById('bulk-upload').disabled = true;
    document.getElementById('bulk-upload').textContent = 'Uploading…';

    var total = bulkRows.length;
    var done = 0;
    var succeeded = [];
    var failed = [];

    setProgress(0, total);

    /**
     * One product, through the same endpoint the single form posts to.
     */
    function send(row, index) {
      return Api.post('/api/products', Form.toPayload(row))
        .then(function () {
          succeeded.push({ index: index, name: row.name });
          markRow(index, 'ok', 'Uploaded.');
        })
        .catch(function (error) {
          failed.push({ index: index, name: row.name, message: error.message });
          markRow(index, 'bad', error.message);
        })
        .finally(function () {
          done += 1;
          setProgress(done, total);
        });
    }

    function runBatch(start) {
      if (start >= total) return Promise.resolve();
      var slice = bulkRows.slice(start, start + BATCH_SIZE);
      return Promise
        .all(slice.map(function (row, offset) {
          return send(row, start + offset);
        }))
        .then(function () {
          return runBatch(start + BATCH_SIZE);
        });
    }

    runBatch(0).then(function () {
      bulkUploading = false;
      document.getElementById('bulk-upload').disabled = false;
      document.getElementById('bulk-upload').textContent = 'Upload Products';
      document.getElementById('bulk-progress-label').textContent = 'Finished';

      renderResults(succeeded, failed, total);

      if (failed.length > 0) {
        var keep = failed.map(function (f) { return bulkRows[f.index]; });
        bulkRows = keep;
        renderBulkRows();
        failed.forEach(function (f, i) { markRow(i, 'bad', f.message); });
      } else {
        bulkRows = [];
        renderBulkRows();
      }

      // Reset to page 1 and reload list
      productsState.page = 1;
      load();
    });
  }

  function renderResults(succeeded, failed, total) {
    bulkResults.innerHTML =
      '<div class="result-summary">' +
        '<div class="result-chip ok">' + succeeded.length + ' of ' + total + ' uploaded</div>' +
        (failed.length > 0
          ? '<div class="result-chip bad">' + failed.length + ' failed</div>'
          : '') +
      '</div>' +
      (failed.length > 0
        ? '<div class="result-list"><h4>Failed rows</h4>' +
            failed.map(function (f) {
              return '<div class="result-line">' +
                '<span class="result-line-no">Row ' + (f.index + 1) + '</span>' +
                '<span class="result-line-name">' + escapeHtml(f.name || 'Untitled') + '</span>' +
                '<span class="result-line-msg">' + escapeHtml(f.message) + '</span>' +
                '</div>';
            }).join('') +
          '</div>'
        : '') +
      (succeeded.length > 0
        ? '<div class="result-list"><h4>Uploaded</h4>' +
            succeeded.map(function (s) {
              return '<div class="result-line">' +
                '<span class="result-line-no">Row ' + (s.index + 1) + '</span>' +
                '<span class="result-line-name">' + escapeHtml(s.name) + '</span>' +
                '</div>';
            }).join('') +
          '</div>'
        : '');

    if (failed.length === 0) {
      toast(succeeded.length + ' products uploaded.');
    } else {
      toast(succeeded.length + ' uploaded, ' + failed.length + ' failed.', 'error');
    }
  }

  // ── Bulk wiring ───────────────────────────────────────

  document.getElementById('bulk-btn').addEventListener('click', function () {
    document.getElementById('bulk-type-picker').innerHTML = typePickerHtml(null);
    Portal.openModal('bulk-type-modal');
  });

  document.getElementById('bulk-type-picker').addEventListener('click', function (event) {
    var button = event.target.closest('[data-type]');
    if (button) openBulkGrid(button.getAttribute('data-type'));
  });

  document.getElementById('bulk-add-row').addEventListener('click', function () {
    addBulkRows(1);
  });
  document.getElementById('bulk-add-ten').addEventListener('click', function () {
    addBulkRows(10);
  });
  document.getElementById('bulk-upload').addEventListener('click', uploadAll);

  function closeBulk() {
    if (bulkUploading) return;
    Portal.closeModal('bulk-modal');
  }

  document.getElementById('bulk-close').addEventListener('click', closeBulk);
  document.getElementById('bulk-cancel').addEventListener('click', closeBulk);
  document.getElementById('bulk-type-close').addEventListener('click', function () {
    Portal.closeModal('bulk-type-modal');
  });
  document.getElementById('bulk-type-cancel').addEventListener('click', function () {
    Portal.closeModal('bulk-type-modal');
  });
  Portal.bindModalDismiss('bulk-type-modal');

  // ══════════════════════════════════════════════════════
  //  LIST WIRING
  // ══════════════════════════════════════════════════════

  host.addEventListener('click', function (event) {
    var act = event.target.getAttribute('data-act');
    if (!act) return;
    var id = parseInt(event.target.getAttribute('data-id'), 10);
    var product = products.filter(function (p) { return p.id === id; })[0];
    if (!product) return;

    if (act === 'edit') {
      openProductModal(product);
      return;
    }

    Portal.confirmAction({
      title: 'Delete this product?',
      message: '"' + product.name + '" will be removed from the menu. This cannot be undone.',
      confirmLabel: 'Delete',
      danger: true,
    }).then(function (ok) {
      if (!ok) return;
      Api.del('/api/products/' + id)
        .then(function () {
          toast('Product deleted.');
          return load();
        })
        .catch(function (error) { toast(error.message, 'error'); });
    });
  });

  document.getElementById('add-btn').addEventListener('click', function () {
    openProductModal(null);
  });
  document.getElementById('modal-close').addEventListener('click', closeProductModal);
  document.getElementById('modal-cancel').addEventListener('click', closeProductModal);
  Portal.bindModalDismiss('product-modal', closeProductModal);

  var catFilterEl = document.getElementById('category-filter');
  if (catFilterEl) {
    catFilterEl.addEventListener('change', function (event) {
      productsState.category_id = event.target.value;
      productsState.page = 1;
      load();
    });
  }

  document.getElementById('search').addEventListener('input', function (event) {
    clearTimeout(searchDebounce);
    var term = event.target.value.trim();
    searchDebounce = setTimeout(function () {
      productsState.search = term;
      productsState.page = 1;
      load();
    }, 300);
  });

  load();
})();
