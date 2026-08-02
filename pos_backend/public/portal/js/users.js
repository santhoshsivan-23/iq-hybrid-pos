/**
 * Users page.
 *
 * Lists every account under the business. The owner's Admin row is shown for
 * context but its actions are disabled — it is the account that grants access
 * to this page, and the API refuses to change it here regardless.
 */

(function () {
  'use strict';

  var Api = Portal.Api;
  var escapeHtml = Portal.escapeHtml;
  var formatDate = Portal.formatDate;
  var toast = Portal.toast;

  var currentUser = Portal.initPage('users');
  if (!currentUser) return;

  var users = [];
  var editingId = null;

  var tableHost = document.getElementById('table-host');
  var searchInput = document.getElementById('search');
  var modalAlert = document.getElementById('modal-alert');
  var passwordInput = document.getElementById('password');
  var passwordHint = document.getElementById('password-hint');
  var saveBtn = document.getElementById('modal-save');

  // ── Rendering ─────────────────────────────────────────

  function statusBadge(status) {
    var cls = status === 'Active' ? 'badge-active' : 'badge-inactive';
    return '<span class="badge ' + cls + '"><span class="dot"></span>' + status + '</span>';
  }

  function roleBadge(role) {
    return role === 'Admin'
      ? '<span class="badge badge-admin">Admin</span>'
      : '<span class="badge badge-staff">Staff</span>';
  }

  function renderStats() {
    var active = users.filter(function (u) { return u.status === 'Active'; });

    document.getElementById('stat-total').textContent = users.length;
    document.getElementById('stat-active').textContent = active.length;
    document.getElementById('stat-inactive').textContent = users.length - active.length;
  }

  function renderRow(user) {
    // The owner account is read-only here; so is your own row, since locking
    // yourself out mid-session is never the intent.
    var isAdmin = user.role === 'Admin';
    var isSelf = user.id === currentUser.id;
    var locked = isAdmin || isSelf;
    var lockReason = isAdmin
      ? 'The administrator account is managed from the Account screen'
      : 'You cannot change your own account here';

    var toggleLabel = user.status === 'Active' ? 'Deactivate' : 'Activate';
    var disabled = locked ? ' disabled title="' + lockReason + '"' : '';

    return (
      '<tr>' +
        '<td>' +
          '<div class="cell-strong">' + escapeHtml(user.username) + '</div>' +
          (isSelf ? '<div class="cell-sub">That’s you</div>' : '') +
        '</td>' +
        '<td>' + escapeHtml(user.email) + '</td>' +
        '<td>' + roleBadge(user.role) + '</td>' +
        '<td>' + statusBadge(user.status) + '</td>' +
        '<td>' + formatDate(user.created_at) + '</td>' +
        '<td class="actions-col"><div class="row-actions">' +
          '<button class="btn-link edit" data-act="edit" data-id="' + user.id + '"' +
            (isAdmin ? ' disabled title="' + lockReason + '"' : '') + '>Edit</button>' +
          '<button class="btn-link" data-act="toggle" data-id="' + user.id + '"' +
            disabled + '>' + toggleLabel + '</button>' +
          '<button class="btn-link danger" data-act="delete" data-id="' + user.id + '"' +
            disabled + '>Delete</button>' +
        '</div></td>' +
      '</tr>'
    );
  }

  function renderTable() {
    var query = searchInput.value.trim().toLowerCase();
    var visible = users.filter(function (user) {
      if (!query) return true;
      return (
        user.username.toLowerCase().indexOf(query) !== -1 ||
        user.email.toLowerCase().indexOf(query) !== -1
      );
    });

    if (users.length === 0) {
      tableHost.innerHTML =
        '<div class="state"><span class="emoji">👥</span>' +
        '<h4>No users yet</h4><p>Add accounts for the waiters and cashiers who ' +
        'will sign in to the POS applications.</p>' +
        '<button class="btn btn-primary" id="empty-add">+ Add User</button></div>';
      document.getElementById('empty-add').addEventListener('click', openCreate);
      return;
    }

    if (visible.length === 0) {
      tableHost.innerHTML =
        '<div class="state"><span class="emoji">🔍</span><h4>No matches</h4>' +
        '<p>No username or email matches “' + escapeHtml(searchInput.value.trim()) + '”.</p></div>';
      return;
    }

    tableHost.innerHTML =
      '<div class="table-wrap"><table>' +
        '<thead><tr>' +
          '<th>Username</th><th>Email</th><th>Role</th>' +
          '<th>Status</th><th>Created</th><th class="actions-col">Actions</th>' +
        '</tr></thead>' +
        '<tbody>' + visible.map(renderRow).join('') + '</tbody>' +
      '</table></div>';
  }

  function showLoading() {
    tableHost.innerHTML =
      '<div class="state"><div class="spinner"></div><p>Loading users…</p></div>';
  }

  // ── Data ──────────────────────────────────────────────

  function load() {
    showLoading();
    return Api.get('/api/users')
      .then(function (payload) {
        users = payload.users || [];
        renderStats();
        renderTable();
      })
      .catch(function (error) {
        tableHost.innerHTML =
          '<div class="state"><span class="emoji">⚠️</span>' +
          '<h4>Could not load users</h4><p>' + escapeHtml(error.message) + '</p></div>';
      });
  }

  // ── Modal ─────────────────────────────────────────────

  function clearModalAlert() {
    modalAlert.className = 'alert';
  }

  function showModalError(message) {
    modalAlert.textContent = message;
    modalAlert.className = 'alert alert-error show';
  }

  function openCreate() {
    editingId = null;
    clearModalAlert();
    document.getElementById('modal-title').textContent = 'Add User';
    document.getElementById('username').value = '';
    document.getElementById('email').value = '';
    passwordInput.value = '';
    passwordInput.placeholder = 'At least 8 characters';
    passwordHint.textContent =
      'Minimum 8 characters, with at least one letter and one number.';
    document.getElementById('status').value = 'Active';
    Portal.openModal('user-modal');
    document.getElementById('username').focus();
  }

  function openEdit(user) {
    editingId = user.id;
    clearModalAlert();
    document.getElementById('modal-title').textContent = 'Edit User';
    document.getElementById('username').value = user.username;
    document.getElementById('email').value = user.email;
    passwordInput.value = '';
    passwordInput.placeholder = 'Leave blank to keep current password';
    passwordHint.textContent =
      'Leave blank to keep the current password, or type a new one to reset it.';
    document.getElementById('status').value = user.status;
    Portal.openModal('user-modal');
    document.getElementById('username').focus();
  }

  function submitForm(event) {
    event.preventDefault();
    clearModalAlert();

    var password = passwordInput.value;
    var body = {
      username: document.getElementById('username').value.trim(),
      email: document.getElementById('email').value.trim(),
      status: document.getElementById('status').value,
    };

    if (!body.username) return showModalError('Username is required.');
    if (!body.email) return showModalError('Email address is required.');

    if (editingId) {
      // Blank means "leave the password alone", so it is only sent when filled.
      if (password) body.password = password;
    } else {
      if (!password) return showModalError('Password is required for a new user.');
      body.password = password;
    }

    saveBtn.disabled = true;
    saveBtn.textContent = 'Saving…';

    var call = editingId
      ? Api.put('/api/users/' + editingId, body)
      : Api.post('/api/users', body);

    call
      .then(function (payload) {
        Portal.closeModal('user-modal');
        toast(payload.message);
        return load();
      })
      .catch(function (error) {
        showModalError(error.message);
      })
      .finally(function () {
        saveBtn.disabled = false;
        saveBtn.textContent = 'Save User';
      });
  }

  // ── Row actions ───────────────────────────────────────

  function toggleStatus(user) {
    var next = user.status === 'Active' ? 'Inactive' : 'Active';

    Portal.confirmAction({
      title: next === 'Active' ? 'Activate user' : 'Deactivate user',
      message:
        next === 'Active'
          ? '“' + user.username + '” will be able to sign in to the POS applications again.'
          : '“' + user.username + '” will be blocked from signing in to the Desktop POS ' +
            'and Mobile POS until reactivated. The account and its credentials are kept.',
      confirmLabel: next === 'Active' ? 'Activate' : 'Deactivate',
      danger: next === 'Inactive',
    }).then(function (confirmed) {
      if (!confirmed) return;

      Api.patch('/api/users/' + user.id + '/status', { status: next })
        .then(function (payload) {
          toast(payload.message);
          return load();
        })
        .catch(function (error) {
          toast(error.message, 'error');
        });
    });
  }

  function removeUser(user) {
    Portal.confirmAction({
      title: 'Delete user',
      message:
        'Delete “' + user.username + '”? This cannot be undone. Deactivate the account ' +
        'instead if the person may return.',
      confirmLabel: 'Delete',
      danger: true,
    }).then(function (confirmed) {
      if (!confirmed) return;

      Api.del('/api/users/' + user.id)
        .then(function (payload) {
          toast(payload.message);
          return load();
        })
        .catch(function (error) {
          toast(error.message, 'error');
        });
    });
  }

  // ── Wiring ────────────────────────────────────────────

  tableHost.addEventListener('click', function (event) {
    var button = event.target.closest('[data-act]');
    if (!button || button.disabled) return;

    var id = Number(button.getAttribute('data-id'));
    var user = users.find(function (item) { return item.id === id; });
    if (!user) return;

    var act = button.getAttribute('data-act');
    if (act === 'edit') openEdit(user);
    else if (act === 'toggle') toggleStatus(user);
    else if (act === 'delete') removeUser(user);
  });

  document.getElementById('add-btn').addEventListener('click', openCreate);
  document.getElementById('modal-close').addEventListener('click', function () {
    Portal.closeModal('user-modal');
  });
  document.getElementById('modal-cancel').addEventListener('click', function () {
    Portal.closeModal('user-modal');
  });
  document.getElementById('user-form').addEventListener('submit', submitForm);
  searchInput.addEventListener('input', renderTable);
  Portal.bindModalDismiss('user-modal');

  load();
})();
