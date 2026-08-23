/**
 * Tables & QR Code Generator for Smart Ordering.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;

  var user = Portal.initPage('tables');
  if (!user) return;

  var tablesState = {
    floors: [],
    tables: [],
    selectedFloorId: 'all',
    search: '',
    editingTableId: null,
    page: 1,
    limit: 20,
  };

  var tableHost = document.getElementById('table-host');
  var paginationHost = document.getElementById('pagination-host');
  var floorTabsHost = document.getElementById('floor-tabs');
  var searchInput = document.getElementById('search-tables');
  var addTableBtn = document.getElementById('add-table-btn');

  var tableModal = document.getElementById('table-modal');
  var tableForm = document.getElementById('table-form');
  var modalTitle = document.getElementById('modal-title');
  var modalAlert = document.getElementById('modal-alert');
  var floorSelect = document.getElementById('table-floor');
  var tableNameInput = document.getElementById('table-name');
  var tableStatusSelect = document.getElementById('table-status');

  var qrModal = document.getElementById('qr-modal');
  var qrTableHeading = document.getElementById('qr-table-heading');
  var qrTableSubheading = document.getElementById('qr-table-subheading');
  var qrImageTag = document.getElementById('qr-image-tag');
  var qrUrlInput = document.getElementById('qr-url-input');
  var qrCopyBtn = document.getElementById('qr-copy-btn');
  var qrDownloadBtn = document.getElementById('qr-download-btn');
  var qrPrintBtn = document.getElementById('qr-print-btn');

  var currentQRData = null;

  // ── Load Floors and Tables ────────────────────────────
  function loadData() {
    tableHost.innerHTML = '<div class="empty-state">Loading tables…</div>';

    Promise.all([
      Api.get('/api/floors'),
      Api.get('/api/tables'),
    ])
      .then(function (results) {
        tablesState.floors = results[0].floors || [];
        tablesState.tables = results[1].tables || [];
        renderFloorTabs();
        renderFloorSelect();
        renderTables();
        updateStats();
      })
      .catch(function (err) {
        tableHost.innerHTML = '<div class="empty-state error">' + escapeHtml(err.message || 'Failed to load tables.') + '</div>';
      });
  }

  function updateStats() {
    var total = tablesState.tables.length;
    var avail = 0;
    var res = 0;
    tablesState.tables.forEach(function (t) {
      if (t.status === 'Available') avail++;
      else res++;
    });

    document.getElementById('stat-tables-total').textContent = total;
    document.getElementById('stat-tables-available').textContent = avail;
    document.getElementById('stat-tables-reserved').textContent = res;
  }

  function renderFloorTabs() {
    var tabsHtml = '<button class="floor-tab' + (tablesState.selectedFloorId === 'all' ? ' active' : '') + '" data-floor="all">All Floors</button>';

    tablesState.floors.forEach(function (f) {
      var isActive = String(tablesState.selectedFloorId) === String(f.id);
      tabsHtml += '<button class="floor-tab' + (isActive ? ' active' : '') + '" data-floor="' + f.id + '">' + escapeHtml(f.name) + '</button>';
    });

    floorTabsHost.innerHTML = tabsHtml;

    floorTabsHost.querySelectorAll('.floor-tab').forEach(function (btn) {
      btn.addEventListener('click', function () {
        tablesState.selectedFloorId = btn.getAttribute('data-floor');
        tablesState.page = 1;
        renderFloorTabs();
        renderTables();
      });
    });
  }

  function renderFloorSelect() {
    floorSelect.innerHTML = tablesState.floors.map(function (f) {
      return '<option value="' + f.id + '">' + escapeHtml(f.name) + '</option>';
    }).join('');
  }

  function renderTables() {
    var filtered = tablesState.tables.filter(function (t) {
      var matchFloor = tablesState.selectedFloorId === 'all' || String(t.floor_id) === String(tablesState.selectedFloorId);
      var matchSearch = true;
      if (tablesState.search) {
        var query = tablesState.search.toLowerCase();
        var nameMatch = (t.table_name || '').toLowerCase().indexOf(query) !== -1;
        var floorMatch = (t.floor_name || '').toLowerCase().indexOf(query) !== -1;
        var idMatch = String(t.id).indexOf(query) !== -1;
        matchSearch = nameMatch || floorMatch || idMatch;
      }
      return matchFloor && matchSearch;
    });

    if (filtered.length === 0) {
      tableHost.innerHTML =
        '<div class="empty-state">' +
          '<div style="font-size:28px;margin-bottom:8px;">🍽️</div>' +
          '<strong>No tables found</strong>' +
          '<p style="color:var(--text-med);font-size:13px;margin-top:4px;">Add a table to generate its unique Smart Ordering QR code.</p>' +
        '</div>';
      if (paginationHost) paginationHost.innerHTML = '';
      return;
    }

    // Client-side pagination on the filtered result set
    var page = tablesState.page;
    var limit = tablesState.limit;
    var totalPages = Math.ceil(filtered.length / limit) || 1;
    // Clamp page to valid range after filter changes
    if (page > totalPages) { tablesState.page = page = totalPages; }
    var start = (page - 1) * limit;
    var pageItems = filtered.slice(start, start + limit);

    var rows = pageItems.map(function (t) {
      var statusBadge = t.status === 'Available'
        ? '<span class="badge badge-primary">Available</span>'
        : '<span class="badge badge-sub">Reserved</span>';

      return (
        '<tr>' +
          '<td><strong>#' + escapeHtml(String(t.id)) + '</strong></td>' +
          '<td><strong style="color:var(--text);">' + escapeHtml(t.table_name) + '</strong></td>' +
          '<td>' + escapeHtml(t.floor_name || 'Ground Floor') + '</td>' +
          '<td>' + statusBadge + '</td>' +
          '<td>' +
            '<div style="display:flex;gap:6px;">' +
              '<button class="btn btn-secondary btn-sm" data-action="copy" data-id="' + t.id + '" title="Copy Table Link">Copy Link</button>' +
              '<button class="btn btn-primary btn-sm" data-action="qr" data-id="' + t.id + '"><span>QR Code</span></button>' +
              '<button class="btn btn-secondary btn-sm" data-action="edit" data-id="' + t.id + '">Edit</button>' +
              '<button class="btn btn-danger btn-sm" data-action="delete" data-id="' + t.id + '" data-name="' + escapeHtml(t.table_name) + '">Delete</button>' +
            '</div>' +
          '</td>' +
        '</tr>'
      );
    }).join('');

    tableHost.innerHTML =
      '<table class="table">' +
        '<thead>' +
          '<tr>' +
            '<th>Table ID</th>' +
            '<th>Table Name</th>' +
            '<th>Floor</th>' +
            '<th>Status</th>' +
            '<th>Actions</th>' +
          '</tr>' +
        '</thead>' +
        '<tbody>' + rows + '</tbody>' +
      '</table>';

    // Pagination controls
    if (paginationHost) {
      if (totalPages <= 1) {
        paginationHost.innerHTML = '';
      } else {
        var from = start + 1;
        var to = Math.min(start + limit, filtered.length);
        var btns = '<button class="pagination-btn" data-page="' + (page - 1) + '"' +
          (page <= 1 ? ' disabled' : '') + '>&#8592; Prev</button>';
        for (var pp = 1; pp <= totalPages; pp++) {
          if (pp === 1 || pp === totalPages || (pp >= page - 2 && pp <= page + 2)) {
            btns += '<button class="pagination-btn' + (pp === page ? ' active' : '') + '" data-page="' + pp + '">' + pp + '</button>';
          } else if (pp === page - 3 || pp === page + 3) {
            btns += '<span class="pagination-ellipsis">\u2026</span>';
          }
        }
        btns += '<button class="pagination-btn" data-page="' + (page + 1) + '"' +
          (page >= totalPages ? ' disabled' : '') + '>Next &#8594;</button>';

        paginationHost.innerHTML =
          '<div class="pagination-wrap">' +
            '<span class="pagination-info">Showing ' + from + '\u2013' + to + ' of ' + filtered.length + ' tables</span>' +
            '<div class="pagination-controls">' + btns + '</div>' +
          '</div>';

        paginationHost.querySelectorAll('[data-page]').forEach(function (btn) {
          btn.addEventListener('click', function () {
            if (btn.disabled) return;
            var pg = parseInt(btn.getAttribute('data-page'), 10);
            if (pg < 1 || pg > totalPages) return;
            tablesState.page = pg;
            renderTables();
          });
        });
      }
    }

    tableHost.querySelectorAll('[data-action="copy"]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = btn.getAttribute('data-id');
        var link = 'http://localhost:5173/?tableId=' + id;
        navigator.clipboard.writeText(link).then(function () {
          var orig = btn.textContent;
          btn.textContent = 'Copied!';
          setTimeout(function () { btn.textContent = orig; }, 1800);
          alert('Table link copied successfully');
        });
      });
    });

    tableHost.querySelectorAll('[data-action="qr"]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = btn.getAttribute('data-id');
        openQRModal(id);
      });
    });

    tableHost.querySelectorAll('[data-action="edit"]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = btn.getAttribute('data-id');
        openEditModal(id);
      });
    });

    tableHost.querySelectorAll('[data-action="delete"]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = btn.getAttribute('data-id');
        var name = btn.getAttribute('data-name');
        handleDeleteTable(id, name);
      });
    });
  }

  // ── QR Modal ──────────────────────────────────────────
  function openQRModal(tableId) {
    qrImageTag.src = '';
    qrUrlInput.value = 'Generating QR code…';
    qrModal.classList.add('active');

    Api.get('/api/tables/' + tableId + '/qr')
      .then(function (res) {
        currentQRData = res;
        qrTableHeading.textContent = res.table_name;
        qrTableSubheading.textContent = (res.floor_name || 'Floor') + ' · Unique ID: #' + res.table_id;
        qrImageTag.src = res.qr_data_url;
        qrUrlInput.value = res.qr_url;
      })
      .catch(function (err) {
        qrUrlInput.value = 'Error: ' + (err.message || 'Could not generate QR');
      });
  }

  document.getElementById('qr-modal-close').addEventListener('click', function () {
    qrModal.classList.remove('active');
  });

  qrCopyBtn.addEventListener('click', function () {
    if (!qrUrlInput.value) return;
    navigator.clipboard.writeText(qrUrlInput.value).then(function () {
      var orig = qrCopyBtn.textContent;
      qrCopyBtn.textContent = 'Copied!';
      setTimeout(function () { qrCopyBtn.textContent = orig; }, 1800);
      alert('Table link copied successfully');
    });
  });

  qrDownloadBtn.addEventListener('click', function () {
    if (!currentQRData || !currentQRData.qr_data_url) return;
    var a = document.createElement('a');
    a.href = currentQRData.qr_data_url;
    a.download = 'Table-' + currentQRData.table_id + '-QR.png';
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
  });

  qrPrintBtn.addEventListener('click', function () {
    window.print();
  });

  // ── Add / Edit Table Modal ────────────────────────────
  function openAddModal() {
    tablesState.editingTableId = null;
    modalTitle.textContent = 'Add Table';
    modalAlert.style.display = 'none';
    tableNameInput.value = '';
    tableStatusSelect.value = 'Available';
    if (tablesState.floors.length > 0) {
      floorSelect.value = tablesState.selectedFloorId !== 'all' ? tablesState.selectedFloorId : tablesState.floors[0].id;
    }
    tableModal.classList.add('active');
  }

  function openEditModal(tableId) {
    var table = tablesState.tables.find(function (t) { return String(t.id) === String(tableId); });
    if (!table) return;

    tablesState.editingTableId = table.id;
    modalTitle.textContent = 'Edit Table #' + table.id;
    modalAlert.style.display = 'none';
    floorSelect.value = table.floor_id;
    tableNameInput.value = table.table_name;
    tableStatusSelect.value = table.status || 'Available';
    tableModal.classList.add('active');
  }

  function closeModal() {
    tableModal.classList.remove('active');
  }

  addTableBtn.addEventListener('click', openAddModal);
  document.getElementById('modal-close').addEventListener('click', closeModal);
  document.getElementById('modal-cancel').addEventListener('click', closeModal);

  tableForm.addEventListener('submit', function (e) {
    e.preventDefault();
    modalAlert.style.display = 'none';

    var payload = {
      floor_id: parseInt(floorSelect.value, 10),
      table_name: tableNameInput.value.trim(),
      status: tableStatusSelect.value,
    };

    if (!payload.table_name) {
      modalAlert.textContent = 'Table name is required.';
      modalAlert.style.display = 'block';
      return;
    }

    var isEdit = !!tablesState.editingTableId;
    var req = isEdit
      ? Api.put('/api/tables/' + tablesState.editingTableId, payload)
      : Api.post('/api/tables', payload);

    req
      .then(function (res) {
        closeModal();
        loadData();
        // Automatically open the QR code for newly saved table!
        if (res.table && res.table.id) {
          openQRModal(res.table.id);
        }
      })
      .catch(function (err) {
        modalAlert.textContent = err.message || 'Failed to save table.';
        modalAlert.style.display = 'block';
      });
  });

  function handleDeleteTable(id, name) {
    Portal.confirm({
      title: 'Delete Table',
      message: 'Are you sure you want to delete table "' + name + '" (ID #' + id + ')?',
      confirmText: 'Delete Table',
      isDanger: true,
      onConfirm: function () {
        return Api.delete('/api/tables/' + id)
          .then(function () {
            loadData();
          })
          .catch(function (err) {
            alert('Failed to delete table: ' + (err.message || 'Unknown error'));
          });
      }
    });
  }

  // ── Search ────────────────────────────────────────────
  var searchTimer = null;
  searchInput.addEventListener('input', function () {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(function () {
      tablesState.search = searchInput.value.trim();
      renderTables();
    }, 250);
  });

  loadData();
})();
