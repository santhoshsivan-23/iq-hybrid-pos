/**
 * Category Management.
 *
 * The same categories the POS reads, through the same endpoints — nothing here
 * writes to a separate table or shape, so a category created in this panel is
 * on the POS category tabs on its next fetch, with no migration step.
 *
 * The field set, the required rule and the Active/Inactive vocabulary come from
 * Portal.ProductForm rather than being retyped here, which is what keeps this
 * page and the product pages agreeing about what a category is.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var toast = Portal.toast;
  var Form = Portal.ProductForm;

  if (!Portal.initPage('categories')) return;

  var categories = [];
  var searchTerm = '';
  var editingId = null;

  var host = document.getElementById('table-host');
  var alertBox = document.getElementById('modal-alert');

  // ── Rendering ─────────────────────────────────────────

  function statusBadge(status) {
    var active = status !== 'Inactive';
    return '<span class="badge ' + (active ? 'badge-active' : 'badge-inactive') +
      '"><span class="dot"></span>' + (active ? 'Active' : 'Inactive') + '</span>';
  }

  function visible() {
    if (!searchTerm) return categories;
    var term = searchTerm.toLowerCase();
    return categories.filter(function (c) {
      return String(c.name || '').toLowerCase().indexOf(term) >= 0 ||
        String(c.description || '').toLowerCase().indexOf(term) >= 0;
    });
  }

  function renderStats() {
    var active = categories.filter(function (c) { return c.status !== 'Inactive'; }).length;
    document.getElementById('stat-total').textContent = categories.length;
    document.getElementById('stat-active').textContent = active;
    document.getElementById('stat-inactive').textContent = categories.length - active;
  }

  function renderTable() {
    var rows = visible();

    if (categories.length === 0) {
      host.innerHTML =
        '<div class="state"><h4>No categories yet</h4>' +
        '<p>Categories group the menu in the POS. Add the first one to start ' +
        'filing products under it.</p></div>';
      return;
    }

    if (rows.length === 0) {
      host.innerHTML =
        '<div class="state"><h4>No matches</h4>' +
        '<p>Nothing matches that search.</p></div>';
      return;
    }

    host.innerHTML =
      '<div class="table-wrap"><table><thead><tr>' +
        '<th>Name</th><th>Description</th><th>Status</th>' +
        '<th class="actions-col">Actions</th>' +
      '</tr></thead><tbody>' +
      rows.map(function (c) {
        return '<tr>' +
          '<td><div class="cell-strong">' + escapeHtml(c.name) + '</div></td>' +
          '<td>' + (c.description ? escapeHtml(c.description) : '—') + '</td>' +
          '<td>' + statusBadge(c.status) + '</td>' +
          '<td class="actions-col"><div class="row-actions">' +
            '<button class="btn-link edit" data-act="edit" data-id="' + c.id + '">Edit</button>' +
            '<button class="btn-link danger" data-act="delete" data-id="' + c.id + '">Delete</button>' +
          '</div></td>' +
        '</tr>';
      }).join('') +
      '</tbody></table></div>';
  }

  // ── Data ──────────────────────────────────────────────

  function load() {
    host.innerHTML = '<div class="state"><div class="spinner"></div><p>Loading categories…</p></div>';

    // all=true returns every category rather than a page, which is what the
    // POS dropdowns read too — the list is small and the page filters locally.
    return Api.get('/api/categories?all=true')
      .then(function (payload) {
        categories = payload.categories || [];
        renderStats();
        renderTable();
      })
      .catch(function (error) {
        host.innerHTML = '<div class="state"><h4>Could not load categories</h4><p>' +
          escapeHtml(error.message) + '</p></div>';
      });
  }

  // ── Modal ─────────────────────────────────────────────

  function showAlert(message) {
    alertBox.textContent = message;
    alertBox.className = 'alert alert-error show';
  }

  function clearAlert() {
    alertBox.className = 'alert alert-error';
  }

  function readForm() {
    return {
      name: document.getElementById('cat_name').value,
      description: document.getElementById('cat_description').value,
      status: document.getElementById('cat_status').value,
    };
  }

  function writeForm(draft) {
    document.getElementById('cat_name').value = draft.name || '';
    document.getElementById('cat_description').value = draft.description || '';
    document.getElementById('cat_status').value = draft.status || 'Active';
  }

  function openModal(category) {
    editingId = category ? category.id : null;
    document.getElementById('modal-title').textContent =
      category ? 'Edit Category' : 'Add Category';
    document.getElementById('modal-save').textContent =
      category ? 'Save Changes' : 'Save Category';

    writeForm(category
      ? { name: category.name, description: category.description, status: category.status }
      : Form.emptyCategory());

    clearAlert();
    Portal.openModal('category-modal');
    document.getElementById('cat_name').focus();
  }

  function closeModal() {
    Portal.closeModal('category-modal');
    editingId = null;
  }

  function submit(event) {
    event.preventDefault();
    clearAlert();

    var draft = readForm();
    var errors = Form.validateCategory(draft);
    if (errors.length > 0) {
      showAlert(errors.join(' '));
      return;
    }

    var body = Form.categoryToPayload(draft);
    var saveBtn = document.getElementById('modal-save');
    saveBtn.disabled = true;
    saveBtn.textContent = 'Saving…';

    var request = editingId
      ? Api.put('/api/categories/' + editingId, body)
      : Api.post('/api/categories', body);

    request
      .then(function () {
        toast(editingId ? 'Category updated.' : 'Category created.');
        closeModal();
        return load();
      })
      .catch(function (error) {
        // 409 is the duplicate-name rule the API enforces, and it belongs next
        // to the field rather than in a corner toast the user has to catch.
        showAlert(error.message);
      })
      .finally(function () {
        saveBtn.disabled = false;
        saveBtn.textContent = editingId ? 'Save Changes' : 'Save Category';
      });
  }

  // ── Row actions ───────────────────────────────────────

  function remove(id) {
    var category = categories.filter(function (c) { return c.id === id; })[0];
    if (!category) return;

    Portal.confirmAction({
      title: 'Delete this category?',
      message: 'Products filed under "' + category.name + '" keep their record but ' +
        'lose this category. This cannot be undone.',
      confirmLabel: 'Delete',
      danger: true,
    }).then(function (ok) {
      if (!ok) return;
      Api.del('/api/categories/' + id)
        .then(function () {
          toast('Category deleted.');
          return load();
        })
        .catch(function (error) {
          toast(error.message, 'error');
        });
    });
  }

  // ── Wiring ────────────────────────────────────────────

  host.addEventListener('click', function (event) {
    var act = event.target.getAttribute('data-act');
    if (!act) return;
    var id = parseInt(event.target.getAttribute('data-id'), 10);

    if (act === 'edit') {
      openModal(categories.filter(function (c) { return c.id === id; })[0]);
    } else if (act === 'delete') {
      remove(id);
    }
  });

  document.getElementById('add-btn').addEventListener('click', function () {
    openModal(null);
  });
  document.getElementById('modal-close').addEventListener('click', closeModal);
  document.getElementById('modal-cancel').addEventListener('click', closeModal);
  document.getElementById('category-form').addEventListener('submit', submit);
  Portal.bindModalDismiss('category-modal', closeModal);

  document.getElementById('search').addEventListener('input', function (event) {
    searchTerm = event.target.value.trim();
    renderTable();
  });

  load();
})();
