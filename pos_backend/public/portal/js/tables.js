/**
 * Tables & QR Code Generator for Smart Ordering · Admin Panel
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var toast = Portal.toast;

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

  var tableForm = document.getElementById('table-form');
  var modalTitle = document.getElementById('modal-title');
  var modalAlert = document.getElementById('modal-alert');
  var floorSelect = document.getElementById('table-floor');
  var tableNameInput = document.getElementById('table-name');
  var tableStatusSelect = document.getElementById('table-status');
  var modalSaveBtn = document.getElementById('modal-save');
  var modalCancelBtn = document.getElementById('modal-cancel');
  var modalCloseBtn = document.getElementById('modal-close');

  var qrTableHeading = document.getElementById('qr-table-heading');
  var qrTableSubheading = document.getElementById('qr-table-subheading');
  var qrImageTag = document.getElementById('qr-image-tag');
  var qrUrlInput = document.getElementById('qr-url-input');
  var qrCopyBtn = document.getElementById('qr-copy-btn');
  var qrDownloadBtn = document.getElementById('qr-download-btn');
  var qrPrintBtn = document.getElementById('qr-print-btn');
  var qrModalCloseBtn = document.getElementById('qr-modal-close');

  var currentQRData = null;

  // ── Load Floors and Tables ────────────────────────────
  function loadData() {
    return Promise.all([
      Api.get('/api/floors'),
      Api.get('/api/tables'),
    ])
      .then(function (results) {
        tablesState.floors = results[0].floors || [];
        tablesState.tables = results[1].tables || [];
        renderFloorTabs();
        renderFloorSelect(tablesState.selectedFloorId !== 'all' ? tablesState.selectedFloorId : null);
        renderTables();
        updateStats();
      })
      .catch(function (err) {
        tableHost.innerHTML =
          '<div class="state"><span class="emoji">⚠️</span>' +
          '<h4>Failed to load tables</h4>' +
          '<p>' + escapeHtml(err.message || 'Cannot reach the server.') + '</p>' +
          '<button class="btn btn-secondary" id="retry-btn">Retry</button>' +
          '</div>';
        var retryBtn = document.getElementById('retry-btn');
        if (retryBtn) retryBtn.addEventListener('click', loadData);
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

    var statTotal = document.getElementById('stat-tables-total');
    var statAvail = document.getElementById('stat-tables-available');
    var statRes = document.getElementById('stat-tables-reserved');

    if (statTotal) statTotal.textContent = total;
    if (statAvail) statAvail.textContent = avail;
    if (statRes) statRes.textContent = res;
  }

  function renderFloorTabs() {
    if (!floorTabsHost) return;

    var allCount = tablesState.tables.length;
    var tabsHtml =
      '<button class="floor-tab' + (tablesState.selectedFloorId === 'all' ? ' active' : '') +
      '" data-floor="all">All Floors (' + allCount + ')</button>';

    tablesState.floors.forEach(function (f) {
      var count = tablesState.tables.filter(function (t) {
        return String(t.floor_id) === String(f.id);
      }).length;
      var isActive = String(tablesState.selectedFloorId) === String(f.id);
      tabsHtml +=
        '<button class="floor-tab' + (isActive ? ' active' : '') + '" data-floor="' + f.id + '">' +
        escapeHtml(f.name) + ' (' + count + ')' +
        '</button>';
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

  function renderFloorSelect(selectedId) {
    if (!floorSelect) return;

    if (!tablesState.floors || tablesState.floors.length === 0) {
      floorSelect.innerHTML = '<option value="" disabled selected>No floors available</option>';
      return;
    }

    var isPlaceholderSelected = !selectedId || selectedId === 'all';
    var optionsHtml =
      '<option value="" disabled' + (isPlaceholderSelected ? ' selected' : '') + '>Select Floor</option>';

    tablesState.floors.forEach(function (f) {
      var isOptionSelected = !isPlaceholderSelected && String(selectedId) === String(f.id);
      optionsHtml +=
        '<option value="' + f.id + '"' + (isOptionSelected ? ' selected' : '') + '>' +
        escapeHtml(f.name) +
        '</option>';
    });

    floorSelect.innerHTML = optionsHtml;
  }

  function renderTables() {
    if (!tableHost) return;

    var filtered = tablesState.tables.filter(function (t) {
      var matchFloor =
        tablesState.selectedFloorId === 'all' ||
        String(t.floor_id) === String(tablesState.selectedFloorId);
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
      var currentFloorObj = tablesState.floors.find(function (f) {
        return String(f.id) === String(tablesState.selectedFloorId);
      });
      var floorLabel = currentFloorObj ? '"' + currentFloorObj.name + '"' : 'selected filter';

      tableHost.innerHTML =
        '<div class="state">' +
        '<span class="emoji">🍽️</span>' +
        '<h4>No tables found</h4>' +
        '<p>No tables available under ' + escapeHtml(floorLabel) + '. Click "Create Table" to add one.</p>' +
        '</div>';
      if (paginationHost) paginationHost.innerHTML = '';
      return;
    }

    // Client-side pagination
    var page = tablesState.page;
    var limit = tablesState.limit;
    var totalPages = Math.ceil(filtered.length / limit) || 1;
    if (page > totalPages) {
      tablesState.page = page = totalPages;
    }
    var start = (page - 1) * limit;
    var pageItems = filtered.slice(start, start + limit);

    var rows = pageItems
      .map(function (t) {
        var statusBadge;
        if (t.has_active_order) {
          statusBadge = '<span class="badge badge-warning" style="background:#fff7ed;color:#ea580c;border:1px solid #ffedd5;"><span class="dot" style="background:#ea580c;"></span>Occupied</span>';
        } else if (t.status === 'Reserved') {
          statusBadge = '<span class="badge badge-sub"><span class="dot"></span>Reserved</span>';
        } else {
          statusBadge = '<span class="badge badge-active"><span class="dot"></span>Available</span>';
        }

        return (
          '<tr>' +
          '<td><strong>#' + escapeHtml(String(t.id)) + '</strong></td>' +
          '<td><div class="cell-strong">' + escapeHtml(t.table_name) + '</div></td>' +
          '<td><span class="code-chip">' + escapeHtml(t.floor_name || 'Floor ' + t.floor_id) + '</span></td>' +
          '<td>' + statusBadge + '</td>' +
          '<td class="actions-col">' +
          '<div class="row-actions">' +
          '<button class="btn btn-secondary btn-sm" data-action="copy" data-id="' + t.id + '" title="Copy Smart Ordering Link">Copy Link</button>' +
          '<button class="btn btn-primary btn-sm" data-action="qr" data-id="' + t.id + '" title="View QR Placard">QR Code</button>' +
          '<button class="btn-link edit" data-action="edit" data-id="' + t.id + '">Edit</button>' +
          '<button class="btn-link danger" data-action="delete" data-id="' + t.id + '" data-name="' + escapeHtml(t.table_name) + '">Delete</button>' +
          '</div>' +
          '</td>' +
          '</tr>'
        );
      })
      .join('');

    tableHost.innerHTML =
      '<div class="table-wrap">' +
      '<table>' +
      '<thead>' +
      '<tr>' +
      '<th style="width: 100px;">Table ID</th>' +
      '<th>Table Name</th>' +
      '<th>Floor</th>' +
      '<th style="width: 130px;">Status</th>' +
      '<th class="actions-col">Actions</th>' +
      '</tr>' +
      '</thead>' +
      '<tbody>' + rows + '</tbody>' +
      '</table>' +
      '</div>';

    // Pagination controls
    if (paginationHost) {
      if (totalPages <= 1) {
        paginationHost.innerHTML = '';
      } else {
        var from = start + 1;
        var to = Math.min(start + limit, filtered.length);
        var btns =
          '<button class="pagination-btn" data-page="' + (page - 1) + '"' +
          (page <= 1 ? ' disabled' : '') + '>&#8592; Prev</button>';

        for (var pp = 1; pp <= totalPages; pp++) {
          if (pp === 1 || pp === totalPages || (pp >= page - 2 && pp <= page + 2)) {
            btns +=
              '<button class="pagination-btn' + (pp === page ? ' active' : '') +
              '" data-page="' + pp + '">' + pp + '</button>';
          } else if (pp === page - 3 || pp === page + 3) {
            btns += '<span class="pagination-ellipsis">…</span>';
          }
        }

        btns +=
          '<button class="pagination-btn" data-page="' + (page + 1) + '"' +
          (page >= totalPages ? ' disabled' : '') + '>Next &#8594;</button>';

        paginationHost.innerHTML =
          '<div class="pagination-wrap">' +
          '<span class="pagination-info">Showing ' + from + '–' + to + ' of ' + filtered.length + ' tables</span>' +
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

    // Attach row action listeners
    tableHost.querySelectorAll('[data-action="copy"]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var id = btn.getAttribute('data-id');
        var link = window.location.origin + '/?tableId=' + id;
        navigator.clipboard.writeText(link).then(function () {
          toast('Table #' + id + ' link copied to clipboard.');
        }).catch(function () {
          toast('Table #' + id + ' link: ' + link);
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

  // ── Modal Alert Helpers ───────────────────────────────
  function clearModalAlert() {
    if (!modalAlert) return;
    modalAlert.textContent = '';
    modalAlert.className = 'alert alert-error';
    modalAlert.style.display = 'none';
  }

  function showModalAlert(message) {
    if (!modalAlert) return;
    modalAlert.textContent = message;
    modalAlert.className = 'alert alert-error show';
    modalAlert.style.display = 'block';
  }

  // ── Add / Edit Table Modal ────────────────────────────
  function openAddModal() {
    tablesState.editingTableId = null;
    if (modalTitle) modalTitle.textContent = 'Create Table';
    if (modalSaveBtn) modalSaveBtn.textContent = 'Create';
    clearModalAlert();

    tableNameInput.value = '';
    tableStatusSelect.value = 'Available';

    // Pre-select active floor tab if one is chosen, otherwise show placeholder
    var preselectedFloorId = tablesState.selectedFloorId !== 'all' ? tablesState.selectedFloorId : null;
    renderFloorSelect(preselectedFloorId);

    Portal.openModal('table-modal');

    if (preselectedFloorId) {
      tableNameInput.focus();
    } else {
      floorSelect.focus();
    }
  }

  function openEditModal(tableId) {
    var table = tablesState.tables.find(function (t) {
      return String(t.id) === String(tableId);
    });
    if (!table) return;

    tablesState.editingTableId = table.id;
    if (modalTitle) modalTitle.textContent = 'Edit Table #' + table.id;
    if (modalSaveBtn) modalSaveBtn.textContent = 'Save Changes';
    clearModalAlert();

    renderFloorSelect(table.floor_id);
    tableNameInput.value = table.table_name || '';
    tableStatusSelect.value = table.status || 'Available';

    Portal.openModal('table-modal');
    tableNameInput.focus();
  }

  function closeModal() {
    Portal.closeModal('table-modal');
    tablesState.editingTableId = null;
    clearModalAlert();
  }

  if (addTableBtn) addTableBtn.addEventListener('click', openAddModal);
  if (modalCloseBtn) modalCloseBtn.addEventListener('click', closeModal);
  if (modalCancelBtn) modalCancelBtn.addEventListener('click', closeModal);
  Portal.bindModalDismiss('table-modal', closeModal);

  if (tableForm) {
    tableForm.addEventListener('submit', function (e) {
      e.preventDefault();
      clearModalAlert();

      var floorVal = floorSelect.value;
      var nameVal = tableNameInput.value.trim();
      var statusVal = tableStatusSelect.value || 'Available';

      if (!floorVal || isNaN(parseInt(floorVal, 10))) {
        showModalAlert('Please select a floor.');
        floorSelect.focus();
        return;
      }

      if (!nameVal) {
        showModalAlert('Table Name is required.');
        tableNameInput.focus();
        return;
      }

      var fid = parseInt(floorVal, 10);
      var payload = {
        floor_id: fid,
        table_name: nameVal,
        status: statusVal,
      };

      var isEdit = !!tablesState.editingTableId;
      modalSaveBtn.disabled = true;
      modalSaveBtn.textContent = isEdit ? 'Saving…' : 'Creating…';

      var req = isEdit
        ? Api.put('/api/tables/' + tablesState.editingTableId, payload)
        : Api.post('/api/tables', payload);

      req
        .then(function (res) {
          closeModal();
          toast(isEdit ? 'Table updated successfully.' : 'Table created successfully.');

          // Switch active floor tab to the selected floor so the table immediately appears under that floor
          tablesState.selectedFloorId = String(payload.floor_id);
          tablesState.page = 1;

          return loadData();
        })
        .catch(function (err) {
          showModalAlert(err.message || 'Failed to save table.');
        })
        .finally(function () {
          modalSaveBtn.disabled = false;
          modalSaveBtn.textContent = isEdit ? 'Save Changes' : 'Create';
        });
    });
  }

  // ── Delete Table ──────────────────────────────────────
  function handleDeleteTable(id, name) {
    Portal.confirmAction({
      title: 'Delete Table',
      message: 'Are you sure you want to delete table "' + name + '" (ID #' + id + ')? This action cannot be undone.',
      confirmLabel: 'Delete Table',
      danger: true,
    }).then(function (confirmed) {
      if (!confirmed) return;

      Api.del('/api/tables/' + id)
        .then(function () {
          toast('Table "' + name + '" deleted successfully.');
          return loadData();
        })
        .catch(function (err) {
          toast(err.message || 'Failed to delete table.', 'error');
        });
    });
  }

  // ── QR Modal ──────────────────────────────────────────
  function openQRModal(tableId) {
    if (!qrImageTag || !qrUrlInput) return;

    qrImageTag.src = '';
    qrUrlInput.value = 'Generating QR code…';
    Portal.openModal('qr-modal');

    Api.get('/api/tables/' + tableId + '/qr')
      .then(function (res) {
        currentQRData = res;
        if (qrTableHeading) qrTableHeading.textContent = res.table_name;
        if (qrTableSubheading) {
          qrTableSubheading.textContent =
            (res.floor_name || 'Floor') + ' · Unique ID: #' + res.table_id;
        }
        qrImageTag.src = res.qr_data_url;
        qrUrlInput.value = res.qr_url;
      })
      .catch(function (err) {
        qrUrlInput.value = 'Error: ' + (err.message || 'Could not generate QR');
      });
  }

  function closeQRModal() {
    Portal.closeModal('qr-modal');
  }

  if (qrModalCloseBtn) qrModalCloseBtn.addEventListener('click', closeQRModal);
  Portal.bindModalDismiss('qr-modal', closeQRModal);

  if (qrCopyBtn) {
    qrCopyBtn.addEventListener('click', function () {
      if (!qrUrlInput.value) return;
      navigator.clipboard.writeText(qrUrlInput.value).then(function () {
        var orig = qrCopyBtn.textContent;
        qrCopyBtn.textContent = 'Copied!';
        toast('QR Code URL copied.');
        setTimeout(function () {
          qrCopyBtn.textContent = orig;
        }, 1800);
      });
    });
  }

  if (qrDownloadBtn) {
    qrDownloadBtn.addEventListener('click', function () {
      if (!currentQRData || !currentQRData.qr_data_url) return;
      var a = document.createElement('a');
      a.href = currentQRData.qr_data_url;
      a.download = 'Table-' + currentQRData.table_id + '-QR.png';
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
    });
  }

  if (qrPrintBtn) {
    qrPrintBtn.addEventListener('click', function () {
      window.print();
    });
  }

  // ── Search ────────────────────────────────────────────
  var searchTimer = null;
  if (searchInput) {
    searchInput.addEventListener('input', function () {
      clearTimeout(searchTimer);
      searchTimer = setTimeout(function () {
        tablesState.search = searchInput.value.trim();
        tablesState.page = 1;
        renderTables();
      }, 250);
    });
  }

  // Initial Load
  loadData();
})();

