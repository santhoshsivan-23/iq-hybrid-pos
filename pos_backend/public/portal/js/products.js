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
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var toast = Portal.toast;
  var Form = Portal.ProductForm;

  if (!Portal.initPage('products')) return;

  var products = [];
  var categories = [];
  var searchTerm = '';

  var host = document.getElementById('table-host');

  // ══════════════════════════════════════════════════════
  //  SHARED FIELD RENDERING
  //
  //  Both the dialog and a bulk row are drawn from the same field list. The
  //  draft object is the source of truth; inputs write straight into it on
  //  change, so nothing has to be scraped back out of the DOM at submit time
  //  (which is where a 500-row grid would otherwise spend its afternoon).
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

  /** One input, keyed by field so the delegated change handler knows where it goes. */
  function fieldControl(field, draft, compact) {
    var value = draft[field.key];
    var attrs = 'data-field="' + field.key + '"';

    if (field.type === 'category') {
      return '<select ' + attrs + '>' + categoryOptions(value) + '</select>';
    }

    if (field.type === 'select') {
      return '<select ' + attrs + '>' + selectOptions(field.options, value || field.def) + '</select>';
    }

    if (field.type === 'image') {
      return (
        '<div class="image-field">' +
          '<input type="file" accept="image/*" ' + attrs + ' data-role="image-file" />' +
          '<span class="image-state" data-role="image-state">' +
            (value ? 'Uploaded' : (compact ? 'None' : 'No image selected')) +
          '</span>' +
        '</div>'
      );
    }

    return '<input type="' + (field.type === 'number' ? 'number' : 'text') + '" ' + attrs +
      (field.step ? ' step="' + field.step + '"' : '') +
      (field.min ? ' min="' + field.min + '"' : '') +
      (field.maxlength ? ' maxlength="' + field.maxlength + '"' : '') +
      (field.placeholder ? ' placeholder="' + escapeHtml(field.placeholder) + '"' : '') +
      ' value="' + escapeHtml(value === null || value === undefined ? '' : value) + '" />';
  }

  function fieldBlock(field, draft) {
    return (
      '<div class="field">' +
        '<label>' + escapeHtml(field.label) + (field.required ? ' *' : '') + '</label>' +
        fieldControl(field, draft, false) +
      '</div>'
    );
  }

  /** The full field set, two to a row, for the single-product dialog. */
  function renderFields(container, draft) {
    var html = '';
    for (var i = 0; i < Form.FIELDS.length; i += 2) {
      var a = Form.FIELDS[i];
      var b = Form.FIELDS[i + 1];
      html += '<div class="field-row">' + fieldBlock(a, draft) +
        (b ? fieldBlock(b, draft) : '') + '</div>';
    }
    container.innerHTML = html;
  }

  /**
   * Writes an input's value back into the draft it belongs to.
   *
   * Shared by the dialog and every bulk row, so a field has one place it is
   * read from however many copies of it are on screen.
   */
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

  function comboPickerHtml(draft) {
    // A combo is built out of other products, and a combo of combos is not
    // something the POS can price — so only non-combo products are offered.
    var choices = products.filter(function (p) {
      return p.product_type !== 'combo';
    });

    if (choices.length === 0) {
      return '<div class="extras-block"><label>Combo items *</label>' +
        '<span class="hint">Add some normal or modifier products first — a combo ' +
        'is built out of them.</span></div>';
    }

    var selected = draft.combo_item_ids || [];
    return (
      '<div class="extras-block">' +
        '<label>Combo items *</label>' +
        '<span class="hint">The products inside this bundle. At least one is required.</span>' +
        '<div class="combo-picker">' +
          choices.map(function (p) {
            var on = selected.indexOf(p.id) >= 0;
            return '<label class="combo-option' + (on ? ' on' : '') + '">' +
              '<input type="checkbox" data-combo-id="' + p.id + '"' + (on ? ' checked' : '') + ' />' +
              '<span>' + escapeHtml(p.name) + '</span>' +
              '</label>';
          }).join('') +
        '</div>' +
      '</div>'
    );
  }

  function renderTypeExtras(container, draft) {
    if (draft.product_type === 'modifier') {
      container.innerHTML = modifierRowsHtml(draft);
    } else if (draft.product_type === 'combo') {
      container.innerHTML = comboPickerHtml(draft);
    } else {
      container.innerHTML = '';
    }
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
  //  LIST
  // ══════════════════════════════════════════════════════

  function typeBadge(type) {
    var cls = type === 'combo' ? 'badge-primary'
      : type === 'modifier' ? 'badge-sub' : 'badge-inactive';
    var label = type === 'combo' ? 'Combo'
      : type === 'modifier' ? 'Modifier' : 'Normal';
    return '<span class="badge ' + cls + '">' + label + '</span>';
  }

  function visible() {
    if (!searchTerm) return products;
    var term = searchTerm.toLowerCase();
    return products.filter(function (p) {
      return String(p.name || '').toLowerCase().indexOf(term) >= 0 ||
        String(p.sku || '').toLowerCase().indexOf(term) >= 0 ||
        String(p.brand || '').toLowerCase().indexOf(term) >= 0;
    });
  }

  function renderStats() {
    function count(type) {
      return products.filter(function (p) { return (p.product_type || 'normal') === type; }).length;
    }
    document.getElementById('stat-total').textContent = products.length;
    document.getElementById('stat-normal').textContent = count('normal');
    document.getElementById('stat-combo').textContent = count('combo');
    document.getElementById('stat-modifier').textContent = count('modifier');
  }

  function categoryName(id) {
    var match = categories.filter(function (c) { return c.id === id; })[0];
    return match ? match.name : '—';
  }

  function renderTable() {
    var rows = visible();

    if (products.length === 0) {
      host.innerHTML =
        '<div class="state"><h4>No products yet</h4>' +
        '<p>Add a product, or use Bulk Add to enter many at once.</p></div>';
      return;
    }

    if (rows.length === 0) {
      host.innerHTML = '<div class="state"><h4>No matches</h4><p>Nothing matches that search.</p></div>';
      return;
    }

    host.innerHTML =
      '<div class="table-wrap"><table><thead><tr>' +
        '<th>Product</th><th>Type</th><th>Category</th><th>Price</th>' +
        '<th>Availability</th><th>Status</th><th class="actions-col">Actions</th>' +
      '</tr></thead><tbody>' +
      rows.map(function (p) {
        var outOfStock = p.stock_status === 'OutOfStock';
        return '<tr>' +
          '<td><div class="cell-strong">' + escapeHtml(p.name) + '</div>' +
            (p.sku ? '<div class="cell-sub">' + escapeHtml(p.sku) + '</div>' : '') + '</td>' +
          '<td>' + typeBadge(p.product_type || 'normal') + '</td>' +
          '<td>' + escapeHtml(categoryName(p.category_id)) + '</td>' +
          '<td>' + Number(p.price || 0).toFixed(2) + '</td>' +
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
  }

  function load() {
    host.innerHTML = '<div class="state"><div class="spinner"></div><p>Loading products…</p></div>';

    return Promise.all([
      Api.get('/api/categories?all=true'),
      // A high limit rather than paging: the combo picker needs every product
      // to choose from, and the page filters locally.
      Api.get('/api/products?page=1&limit=500'),
    ])
      .then(function (results) {
        categories = results[0].categories || [];
        products = results[1].products || [];
        renderStats();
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

    document.getElementById('modal-title').textContent =
      product ? 'Edit Product' : 'Add Product';
    document.getElementById('modal-save').textContent =
      product ? 'Save Changes' : 'Save Product';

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
    // Redrawn rather than patched: the extras block below is a different shape
    // per type, and the draft keeps its field values across the switch.
    redrawModal();
  });

  fieldsHost.addEventListener('change', function (event) {
    if (event.target.getAttribute('data-role') === 'image-file') {
      handleImagePick(event.target, draft);
      return;
    }
    applyChange(event.target, draft);
  });
  fieldsHost.addEventListener('input', function (event) {
    if (event.target.getAttribute('data-role') === 'image-file') return;
    applyChange(event.target, draft);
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

  extrasHost.addEventListener('change', function (event) {
    var comboId = event.target.getAttribute('data-combo-id');
    if (comboId === null) return;
    var id = parseInt(comboId, 10);
    var at = draft.combo_item_ids.indexOf(id);
    if (event.target.checked && at < 0) draft.combo_item_ids.push(id);
    if (!event.target.checked && at >= 0) draft.combo_item_ids.splice(at, 1);
    event.target.closest('.combo-option').classList.toggle('on', event.target.checked);
  });

  /** Uploads a picked image and stores the served URL on the draft. */
  function handleImagePick(input, target) {
    var file = input.files && input.files[0];
    if (!file) return;

    var state = input.parentNode.querySelector('[data-role="image-state"]');
    state.textContent = 'Uploading…';

    Form.uploadImage(file)
      .then(function (url) {
        target.image_url = url;
        state.textContent = 'Uploaded';
      })
      .catch(function (error) {
        target.image_url = '';
        state.textContent = 'Upload failed';
        toast(error.message, 'error');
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

  function showBulkAlert(message) {
    bulkAlert.innerHTML = message;
    bulkAlert.className = 'alert alert-error show';
  }

  function clearBulkAlert() {
    bulkAlert.className = 'alert alert-error';
  }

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
    if (bulkType === 'combo') extras = comboPickerHtml(row);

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
        (extras ? '<div class="bulk-extras">' + extras + '</div>' : '') +
        '<div class="bulk-row-status" data-role="row-status"></div>' +
      '</div>'
    );
  }

  function renderBulkRows() {
    bulkRowsHost.innerHTML = bulkRows.map(bulkRowHtml).join('');
    document.getElementById('bulk-count').textContent =
      bulkRows.length + (bulkRows.length === 1 ? ' row' : ' rows');
  }

  function addBulkRows(count) {
    for (var i = 0; i < count; i++) {
      bulkRows.push(Form.emptyProduct(bulkType));
    }
    renderBulkRows();
    // The newest row is the one about to be typed into.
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
    applyChange(event.target, row);
  });

  bulkRowsHost.addEventListener('change', function (event) {
    var found = rowFor(event.target);
    if (!found) return;
    var row = bulkRows[found.index];

    if (event.target.getAttribute('data-role') === 'image-file') {
      handleImagePick(event.target, row);
      return;
    }

    var comboId = event.target.getAttribute('data-combo-id');
    if (comboId !== null) {
      var id = parseInt(comboId, 10);
      var at = row.combo_item_ids.indexOf(id);
      if (event.target.checked && at < 0) row.combo_item_ids.push(id);
      if (!event.target.checked && at >= 0) row.combo_item_ids.splice(at, 1);
      event.target.closest('.combo-option').classList.toggle('on', event.target.checked);
      return;
    }

    if (!event.target.getAttribute('data-mod')) applyChange(event.target, row);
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
   * time. Nothing is uploaded until the whole grid is clean, so a run can never
   * leave the catalogue half-populated from a form that was going to be
   * rejected anyway.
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

    var problems = validateAll();
    if (problems.length > 0) {
      showBulkAlert(
        problems.length + (problems.length === 1 ? ' row needs' : ' rows need') +
        ' fixing before anything is uploaded:<br />' +
        problems.slice(0, 10).map(function (p) {
          return 'Row ' + (p.index + 1) + ': ' + escapeHtml(p.errors.join(' '));
        }).join('<br />') +
        (problems.length > 10 ? '<br />…and ' + (problems.length - 10) + ' more.' : '')
      );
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
     *
     * The rejection is caught here, per row, so a failure is recorded and the
     * batch carries on. That is the whole "one bad row must not crash the
     * upload" rule: there is no path by which a single rejection reaches the
     * batch promise.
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

      // Only the rows that failed are left in the grid, so pressing Upload
      // again retries exactly those. Re-sending the successful ones would
      // duplicate them — the API has no idea they are the same product.
      if (failed.length > 0) {
        var keep = failed.map(function (f) { return bulkRows[f.index]; });
        bulkRows = keep;
        renderBulkRows();
        failed.forEach(function (f, i) { markRow(i, 'bad', f.message); });
      } else {
        bulkRows = [];
        renderBulkRows();
      }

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

  document.getElementById('search').addEventListener('input', function (event) {
    searchTerm = event.target.value.trim();
    renderTable();
  });

  load();
})();
