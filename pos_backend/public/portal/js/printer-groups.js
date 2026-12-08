/**
 * Printer Group Management.
 *
 * Configures which categories or individual products should be printed by a particular printer.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var toast = Portal.toast;

  if (!Portal.initPage('printer-groups')) return;

  var state = {
    groups: [],
    categories: [],
    products: [],
    search: '',
    typeFilter: '',
    editingId: null,
    locationPicker: null,
    assignmentType: 'Category',
    selectedCategoryIds: new Set(),
    selectedProductIds: new Set(),
    categorySearch: '',
    productSearch: '',
  };

  var host = document.getElementById('table-host');
  var alertBox = document.getElementById('modal-alert');
  var modal = document.getElementById('printer-group-modal');
  var modalTitle = document.getElementById('modal-title');
  var form = document.getElementById('printer-group-form');
  var submitBtn = document.getElementById('modal-submit');

  var cardTypeCategory = document.getElementById('card-type-category');
  var cardTypeProduct = document.getElementById('card-type-product');
  var radioCategory = document.getElementById('type-category');
  var radioProduct = document.getElementById('type-product');
  var sectionCategory = document.getElementById('section-category');
  var sectionProduct = document.getElementById('section-product');

  var categoryListEl = document.getElementById('category-list');
  var productListEl = document.getElementById('product-list');
  var categoryTagsEl = document.getElementById('category-selected-tags');
  var productTagsEl = document.getElementById('product-selected-tags');
  var categoryCountLabel = document.getElementById('category-count-label');
  var productCountLabel = document.getElementById('product-count-label');

  var categorySearchInput = document.getElementById('category-search');
  var productSearchInput = document.getElementById('product-search');

  // ── Stat Counters ─────────────────────────────────────────

  function renderStats() {
    var total = state.groups.length;
    var categoryBased = 0;
    var productBased = 0;
    var defaultCount = 0;

    state.groups.forEach(function (g) {
      if (g.assignment_type === 'Product') {
        productBased++;
        if (!g.product_ids || g.product_ids.length === 0) defaultCount++;
      } else {
        categoryBased++;
        if (!g.category_ids || g.category_ids.length === 0) defaultCount++;
      }
    });

    document.getElementById('stat-total').textContent = total;
    document.getElementById('stat-category').textContent = categoryBased;
    document.getElementById('stat-product').textContent = productBased;
    document.getElementById('stat-default').textContent = defaultCount;
  }

  // ── Table Rendering ───────────────────────────────────────

  function renderTable() {
    var filtered = state.groups.filter(function (g) {
      var matchesSearch = !state.search ||
        (g.name && g.name.toLowerCase().indexOf(state.search.toLowerCase()) !== -1) ||
        (g.description && g.description.toLowerCase().indexOf(state.search.toLowerCase()) !== -1);

      var matchesType = !state.typeFilter || g.assignment_type === state.typeFilter;

      return matchesSearch && matchesType;
    });

    if (state.groups.length === 0) {
      host.innerHTML =
        '<div class="state"><h4>No printer groups yet</h4>' +
        '<p>Create your first printer group to route categories or specific products to dedicated printers.</p>' +
        '<button class="btn btn-primary" id="empty-add-btn">+ Add Printer Group</button></div>';

      var emptyAdd = document.getElementById('empty-add-btn');
      if (emptyAdd) emptyAdd.addEventListener('click', openAddModal);
      return;
    }

    if (filtered.length === 0) {
      host.innerHTML =
        '<div class="state"><h4>No matching printer groups</h4>' +
        '<p>Try adjusting your search query or type filter.</p></div>';
      return;
    }

    host.innerHTML =
      '<div class="table-wrap"><table><thead><tr>' +
        '<th>Group Name</th>' +
        '<th>Locations</th>' +
        '<th>Assignment Type</th>' +
        '<th>Assigned Items (Coverage)</th>' +
        '<th class="actions-col">Actions</th>' +
      '</tr></thead><tbody>' +
      filtered.map(function (g) {
        var isCat = g.assignment_type === 'Category';
        var typeBadge = isCat
          ? '<span class="badge badge-type-category"><span class="dot"></span>Category</span>'
          : '<span class="badge badge-type-product"><span class="dot"></span>Product</span>';

        var coverageHtml = '';
        if (isCat) {
          if (!g.category_ids || g.category_ids.length === 0) {
            coverageHtml = '<span class="badge badge-default-all">All Categories (Default Print)</span>';
          } else {
            var names = g.category_names || [];
            var displayNames = names.slice(0, 4);
            var remaining = names.length - displayNames.length;
            coverageHtml =
              '<div style="margin-bottom: 3px; font-weight: 600; font-size: 12.5px;">' +
                g.category_ids.length + ' Categories' +
              '</div>' +
              '<div class="item-tags-cell">' +
                displayNames.map(function (n) {
                  return '<span class="item-chip">' + escapeHtml(n) + '</span>';
                }).join('') +
                (remaining > 0 ? '<span class="item-chip" style="background:#e2e8f0; font-weight:600;">+' + remaining + ' more</span>' : '') +
              '</div>';
          }
        } else {
          if (!g.product_ids || g.product_ids.length === 0) {
            coverageHtml = '<span class="badge badge-default-all">All Products (Default Print)</span>';
          } else {
            var pNames = g.product_names || [];
            var displayPNames = pNames.slice(0, 4);
            var pRemaining = pNames.length - displayPNames.length;
            coverageHtml =
              '<div style="margin-bottom: 3px; font-weight: 600; font-size: 12.5px;">' +
                g.product_ids.length + ' Products' +
              '</div>' +
              '<div class="item-tags-cell">' +
                displayPNames.map(function (n) {
                  return '<span class="item-chip">' + escapeHtml(n) + '</span>';
                }).join('') +
                (pRemaining > 0 ? '<span class="item-chip" style="background:#e2e8f0; font-weight:600;">+' + pRemaining + ' more</span>' : '') +
              '</div>';
          }
        }

        var descHtml = g.description
          ? '<div style="font-size: 12px; color: var(--text-light); margin-top: 2px;">' + escapeHtml(g.description) + '</div>'
          : '';

        return '<tr>' +
          '<td>' +
            '<div class="cell-strong">' + escapeHtml(g.name) + '</div>' +
            descHtml +
          '</td>' +
          '<td>' + Portal.renderLocationBadges(g, 2) + '</td>' +
          '<td>' + typeBadge + '</td>' +
          '<td>' + coverageHtml + '</td>' +
          '<td class="actions-col"><div class="row-actions">' +
            '<button class="btn-link edit" data-act="edit" data-id="' + g.id + '">Edit</button>' +
            '<button class="btn-link danger" data-act="delete" data-id="' + g.id + '">Delete</button>' +
          '</div></td>' +
        '</tr>';
      }).join('') +
      '</tbody></table></div>';
  }

  // ── Category List & Tags ──────────────────────────────────

  function renderCategoryList() {
    var search = state.categorySearch.trim().toLowerCase();
    var filtered = state.categories.filter(function (c) {
      return !search || (c.name && c.name.toLowerCase().indexOf(search) !== -1);
    });

    if (filtered.length === 0) {
      categoryListEl.innerHTML = '<div style="padding:12px; text-align:center; font-size:12.5px; color:var(--text-light);">No categories match search.</div>';
      return;
    }

    categoryListEl.innerHTML = filtered.map(function (c) {
      var isChecked = state.selectedCategoryIds.has(c.id);
      return (
        '<div class="picker-item' + (isChecked ? ' checked' : '') + '" data-cat-id="' + c.id + '">' +
          '<input type="checkbox" ' + (isChecked ? 'checked' : '') + ' data-cat-id="' + c.id + '" />' +
          '<div class="picker-item-details">' +
            '<span class="picker-item-name">' + escapeHtml(c.name) + '</span>' +
            '<span class="picker-item-meta">' + (c.status === 'Inactive' ? '<span class="badge badge-inactive">Inactive</span>' : '') + '</span>' +
          '</div>' +
        '</div>'
      );
    }).join('');

    renderCategoryTags();
  }

  function renderCategoryTags() {
    var count = state.selectedCategoryIds.size;
    categoryCountLabel.textContent = count + ' selected';

    if (count === 0) {
      categoryTagsEl.innerHTML = '<span style="font-size:11.5px; color:var(--text-light); padding:2px 4px;">No categories selected (Default: All products printed)</span>';
      return;
    }

    var catMap = new Map();
    state.categories.forEach(function (c) { catMap.set(c.id, c.name); });

    var pills = [];
    state.selectedCategoryIds.forEach(function (id) {
      var name = catMap.get(id) || ('Category #' + id);
      pills.push(
        '<span class="tag-pill tag-category">' +
          '<span>' + escapeHtml(name) + '</span>' +
          '<span class="remove-tag" data-remove-cat="' + id + '" title="Remove">&times;</span>' +
        '</span>'
      );
    });

    categoryTagsEl.innerHTML = pills.join('');
  }

  // ── Product List & Tags ───────────────────────────────────

  function renderProductList() {
    var search = state.productSearch.trim().toLowerCase();
    var filtered = state.products.filter(function (p) {
      var matchesName = p.name && p.name.toLowerCase().indexOf(search) !== -1;
      var matchesCat = p.category_name && p.category_name.toLowerCase().indexOf(search) !== -1;
      var matchesSku = p.sku && p.sku.toLowerCase().indexOf(search) !== -1;
      return !search || matchesName || matchesCat || matchesSku;
    });

    if (filtered.length === 0) {
      productListEl.innerHTML = '<div style="padding:12px; text-align:center; font-size:12.5px; color:var(--text-light);">No products match search.</div>';
      return;
    }

    productListEl.innerHTML = filtered.map(function (p) {
      var isChecked = state.selectedProductIds.has(p.id);
      var priceStr = 'Rs ' + (parseFloat(p.price) || 0).toFixed(2);
      return (
        '<div class="picker-item' + (isChecked ? ' checked' : '') + '" data-prod-id="' + p.id + '">' +
          '<input type="checkbox" ' + (isChecked ? 'checked' : '') + ' data-prod-id="' + p.id + '" />' +
          '<div class="picker-item-details">' +
            '<div>' +
              '<span class="picker-item-name">' + escapeHtml(p.name) + '</span>' +
              (p.category_name ? ' <span style="font-size:11px; color:var(--text-light);">(' + escapeHtml(p.category_name) + ')</span>' : '') +
            '</div>' +
            '<span class="picker-item-meta">' +
              '<span>' + priceStr + '</span>' +
            '</span>' +
          '</div>' +
        '</div>'
      );
    }).join('');

    renderProductTags();
  }

  function renderProductTags() {
    var count = state.selectedProductIds.size;
    productCountLabel.textContent = count + ' selected';

    if (count === 0) {
      productTagsEl.innerHTML = '<span style="font-size:11.5px; color:var(--text-light); padding:2px 4px;">No products selected (Default: All products printed)</span>';
      return;
    }

    var prodMap = new Map();
    state.products.forEach(function (p) { prodMap.set(p.id, p.name); });

    var pills = [];
    state.selectedProductIds.forEach(function (id) {
      var name = prodMap.get(id) || ('Product #' + id);
      pills.push(
        '<span class="tag-pill">' +
          '<span>' + escapeHtml(name) + '</span>' +
          '<span class="remove-tag" data-remove-prod="' + id + '" title="Remove">&times;</span>' +
        '</span>'
      );
    });

    productTagsEl.innerHTML = pills.join('');
  }

  // ── Assignment Type Switching ─────────────────────────────

  function setAssignmentType(type) {
    state.assignmentType = type;

    if (type === 'Category') {
      radioCategory.checked = true;
      radioProduct.checked = false;
      cardTypeCategory.classList.add('selected');
      cardTypeProduct.classList.remove('selected');
      sectionCategory.style.display = 'block';
      sectionProduct.style.display = 'none';
      renderCategoryList();
    } else {
      radioCategory.checked = false;
      radioProduct.checked = true;
      cardTypeCategory.classList.remove('selected');
      cardTypeProduct.classList.add('selected');
      sectionCategory.style.display = 'none';
      sectionProduct.style.display = 'block';
      renderProductList();
    }
  }

  // ── Modal Actions ─────────────────────────────────────────

  function mountLocationPicker(selectedIds) {
    state.locationPicker = Portal.LocationPicker.mount('printer-group-location-picker', {
      mode: 'multi',
      selectedIds: selectedIds,
      label: 'Assign to Locations *',
      hint: 'Select every location where this printer group can be attached to printers.',
    });
  }

  function openAddModal() {
    state.editingId = null;
    modalTitle.textContent = 'Add Printer Group';
    submitBtn.textContent = 'Save Printer Group';
    form.reset();
    alertBox.classList.remove('show');
    alertBox.textContent = '';

    var defLoc = Portal.Location.resolveForWrite();
    mountLocationPicker(defLoc ? [defLoc] : undefined);

    state.selectedCategoryIds.clear();
    state.selectedProductIds.clear();
    state.categorySearch = '';
    state.productSearch = '';
    if (categorySearchInput) categorySearchInput.value = '';
    if (productSearchInput) productSearchInput.value = '';

    setAssignmentType('Category');
    Portal.openModal('printer-group-modal');
    document.getElementById('group-name').focus();
  }

  function openEditModal(group) {
    state.editingId = group.id;
    modalTitle.textContent = 'Edit Printer Group';
    submitBtn.textContent = 'Update Printer Group';
    alertBox.classList.remove('show');
    alertBox.textContent = '';

    document.getElementById('group-name').value = group.name || '';
    document.getElementById('group-description').value = group.description || '';

    var locIds = Array.isArray(group.location_ids) && group.location_ids.length > 0
      ? group.location_ids
      : (group.location_id ? [group.location_id] : undefined);
    mountLocationPicker(locIds);

    state.selectedCategoryIds = new Set(group.category_ids || []);
    state.selectedProductIds = new Set(group.product_ids || []);
    state.categorySearch = '';
    state.productSearch = '';
    if (categorySearchInput) categorySearchInput.value = '';
    if (productSearchInput) productSearchInput.value = '';

    setAssignmentType(group.assignment_type === 'Product' ? 'Product' : 'Category');
    Portal.openModal('printer-group-modal');
    document.getElementById('group-name').focus();
  }

  // ── Form Submission ───────────────────────────────────────

  function handleSubmit(e) {
    e.preventDefault();

    var name = (document.getElementById('group-name').value || '').trim();
    var description = (document.getElementById('group-description').value || '').trim();

    if (!name) {
      alertBox.textContent = 'Please enter a printer group name.';
      alertBox.classList.add('show');
      return;
    }

    var locErr = state.locationPicker ? state.locationPicker.validate() : null;
    if (locErr) {
      alertBox.textContent = locErr;
      alertBox.classList.add('show');
      return;
    }

    var selectedLocationIds = state.locationPicker
      ? state.locationPicker.getSelectedIds()
      : [];
    if (selectedLocationIds.length === 0) {
      var fallbackLoc = Portal.Location.resolveForWrite();
      if (fallbackLoc) selectedLocationIds = [fallbackLoc];
    }

    var payload = {
      name: name,
      description: description || null,
      assignment_type: state.assignmentType,
      location_ids: selectedLocationIds,
      location_id: selectedLocationIds[0],
      category_ids: state.assignmentType === 'Category' ? Array.from(state.selectedCategoryIds) : [],
      product_ids: state.assignmentType === 'Product' ? Array.from(state.selectedProductIds) : [],
    };

    submitBtn.disabled = true;
    submitBtn.textContent = state.editingId ? 'Updating...' : 'Saving...';
    alertBox.classList.remove('show');

    var reqOpts = selectedLocationIds.length > 1
      ? { locationId: 'all' }
      : (selectedLocationIds[0] ? { locationId: selectedLocationIds[0] } : undefined);
    var request = state.editingId
      ? Api.put('/api/printer-groups/' + state.editingId, payload, reqOpts)
      : Api.post('/api/printer-groups', payload, reqOpts);

    request
      .then(function (res) {
        Portal.closeModal('printer-group-modal');
        toast(res.message || 'Printer group saved successfully.');
        loadData();
      })
      .catch(function (err) {
        alertBox.textContent = err.message || 'Failed to save printer group.';
        alertBox.classList.add('show');
      })
      .finally(function () {
        submitBtn.disabled = false;
        submitBtn.textContent = state.editingId ? 'Update Printer Group' : 'Save Printer Group';
      });
  }

  // ── Delete Group ──────────────────────────────────────────

  function handleDelete(id) {
    var group = state.groups.find(function (g) { return g.id === id; });
    var name = group ? group.name : 'this printer group';

    Portal.confirmAction({
      title: 'Delete Printer Group',
      message: 'Are you sure you want to delete "' + name + '"? Printers using this group will fall back to their default printing behavior.',
      confirmLabel: 'Delete Group',
      danger: true,
    }).then(function (confirmed) {
      if (!confirmed) return;

      var gLocId = group
        ? (group.location_id || (Array.isArray(group.location_ids) && group.location_ids[0]))
        : null;
      Api.del('/api/printer-groups/' + id, gLocId ? { locationId: gLocId } : undefined)
        .then(function (res) {
          toast(res.message || 'Printer group deleted.');
          loadData();
        })
        .catch(function (err) {
          toast(err.message || 'Could not delete printer group.', 'error');
        });
    });
  }

  // ── Event Listeners ───────────────────────────────────────

  function bindEvents() {
    document.getElementById('add-btn').addEventListener('click', openAddModal);

    cardTypeCategory.addEventListener('click', function () {
      setAssignmentType('Category');
    });
    cardTypeProduct.addEventListener('click', function () {
      setAssignmentType('Product');
    });

    // Category search
    if (categorySearchInput) {
      categorySearchInput.addEventListener('input', function (e) {
        state.categorySearch = e.target.value;
        renderCategoryList();
      });
    }

    // Product search
    if (productSearchInput) {
      productSearchInput.addEventListener('input', function (e) {
        state.productSearch = e.target.value;
        renderProductList();
      });
    }

    // Category item click & checkbox toggle
    categoryListEl.addEventListener('click', function (e) {
      var item = e.target.closest('[data-cat-id]');
      if (!item) return;
      var catId = parseInt(item.getAttribute('data-cat-id'), 10);
      if (isNaN(catId)) return;

      if (state.selectedCategoryIds.has(catId)) {
        state.selectedCategoryIds.delete(catId);
      } else {
        state.selectedCategoryIds.add(catId);
      }
      renderCategoryList();
    });

    // Category quick buttons
    document.getElementById('category-select-all').addEventListener('click', function () {
      var search = state.categorySearch.trim().toLowerCase();
      state.categories.forEach(function (c) {
        if (!search || (c.name && c.name.toLowerCase().indexOf(search) !== -1)) {
          state.selectedCategoryIds.add(c.id);
        }
      });
      renderCategoryList();
    });

    document.getElementById('category-clear-all').addEventListener('click', function () {
      state.selectedCategoryIds.clear();
      renderCategoryList();
    });

    // Category remove tag pill click
    categoryTagsEl.addEventListener('click', function (e) {
      var btn = e.target.closest('[data-remove-cat]');
      if (!btn) return;
      var id = parseInt(btn.getAttribute('data-remove-cat'), 10);
      if (!isNaN(id)) {
        state.selectedCategoryIds.delete(id);
        renderCategoryList();
      }
    });

    // Product item click & checkbox toggle
    productListEl.addEventListener('click', function (e) {
      var item = e.target.closest('[data-prod-id]');
      if (!item) return;
      var prodId = parseInt(item.getAttribute('data-prod-id'), 10);
      if (isNaN(prodId)) return;

      if (state.selectedProductIds.has(prodId)) {
        state.selectedProductIds.delete(prodId);
      } else {
        state.selectedProductIds.add(prodId);
      }
      renderProductList();
    });

    // Product quick buttons
    document.getElementById('product-select-all').addEventListener('click', function () {
      var search = state.productSearch.trim().toLowerCase();
      state.products.forEach(function (p) {
        var matches = !search ||
          (p.name && p.name.toLowerCase().indexOf(search) !== -1) ||
          (p.category_name && p.category_name.toLowerCase().indexOf(search) !== -1) ||
          (p.sku && p.sku.toLowerCase().indexOf(search) !== -1);
        if (matches) {
          state.selectedProductIds.add(p.id);
        }
      });
      renderProductList();
    });

    document.getElementById('product-clear-all').addEventListener('click', function () {
      state.selectedProductIds.clear();
      renderProductList();
    });

    // Product remove tag pill click
    productTagsEl.addEventListener('click', function (e) {
      var btn = e.target.closest('[data-remove-prod]');
      if (!btn) return;
      var id = parseInt(btn.getAttribute('data-remove-prod'), 10);
      if (!isNaN(id)) {
        state.selectedProductIds.delete(id);
        renderProductList();
      }
    });

    // Table actions (edit / delete)
    host.addEventListener('click', function (e) {
      var btn = e.target.closest('button[data-act]');
      if (!btn) return;
      var act = btn.getAttribute('data-act');
      var id = parseInt(btn.getAttribute('data-id'), 10);
      if (isNaN(id)) return;

      if (act === 'edit') {
        var group = state.groups.find(function (g) { return g.id === id; });
        if (group) openEditModal(group);
      } else if (act === 'delete') {
        handleDelete(id);
      }
    });

    // Search and filter
    var searchInput = document.getElementById('search');
    searchInput.addEventListener('input', function (e) {
      state.search = e.target.value.trim();
      renderTable();
    });

    var filterSelect = document.getElementById('filter-type');
    filterSelect.addEventListener('change', function (e) {
      state.typeFilter = e.target.value;
      renderTable();
    });

    // Modal dismiss & cancel
    Portal.bindModalDismiss('printer-group-modal');
    document.getElementById('modal-close').addEventListener('click', function () {
      Portal.closeModal('printer-group-modal');
    });
    document.getElementById('modal-cancel').addEventListener('click', function () {
      Portal.closeModal('printer-group-modal');
    });

    form.addEventListener('submit', handleSubmit);
  }

  // ── Initial Load ──────────────────────────────────────────

  function loadData() {
    Promise.all([
      Api.get('/api/printer-groups'),
      Api.get('/api/categories?all=true', { locationId: 'all' }),
      Api.get('/api/products?all=true', { locationId: 'all' }),
    ])
      .then(function (results) {
        var groupRes = results[0];
        var catRes = results[1];
        var prodRes = results[2];

        state.groups = (groupRes && groupRes.printer_groups) || [];
        state.categories = (catRes && (catRes.categories || catRes.data)) || [];
        state.products = (prodRes && (prodRes.products || prodRes.data)) || [];

        renderStats();
        renderTable();
      })
      .catch(function (err) {
        host.innerHTML =
          '<div class="state"><h4>Could not load printer groups</h4>' +
          '<p>' + escapeHtml(err.message || 'Please check server connection.') + '</p></div>';
      });
  }

  window.addEventListener('portal:location-change', loadData);
  bindEvents();
  Portal.Location.ready().then(loadData);
})();
