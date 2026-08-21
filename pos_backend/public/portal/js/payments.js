/* Payment Methods Management JS */
(function () {
  const API_BASE = '/api/payment-methods';

  let paymentMethods = [];

  const tbody = document.getElementById('payments-tbody');
  const statTotal = document.getElementById('stat-total');
  const statEnabled = document.getElementById('stat-enabled');
  const statDisabled = document.getElementById('stat-disabled');

  const modal = document.getElementById('payment-modal');
  const modalTitle = document.getElementById('payment-modal-title');
  const fieldId = document.getElementById('field-id');
  const fieldName = document.getElementById('field-name');
  const fieldCode = document.getElementById('field-code');
  const fieldOrder = document.getElementById('field-order');
  const fieldEnabled = document.getElementById('field-enabled');
  const formError = document.getElementById('payment-form-error');

  const btnAdd = document.getElementById('btn-add-payment');
  const btnCloseModal = document.getElementById('btn-close-modal');
  const btnCancelModal = document.getElementById('btn-cancel-modal');
  const btnSave = document.getElementById('btn-save-payment');

  async function loadPaymentMethods() {
    try {
      tbody.innerHTML = '<tr><td colspan="6" class="table-empty">Loading payment methods…</td></tr>';
      const res = await fetch(API_BASE);
      const data = await res.json();

      if (data.success && Array.isArray(data.payment_methods)) {
        paymentMethods = data.payment_methods;
        renderTable();
        updateStats();
      } else {
        tbody.innerHTML = '<tr><td colspan="6" class="table-empty">Failed to load payment methods.</td></tr>';
      }
    } catch (err) {
      console.error(err);
      tbody.innerHTML = '<tr><td colspan="6" class="table-empty">Network error loading payment methods.</td></tr>';
    }
  }

  function updateStats() {
    const total = paymentMethods.length;
    const enabled = paymentMethods.filter(m => m.is_enabled === 1).length;
    const disabled = total - enabled;

    statTotal.textContent = total;
    statEnabled.textContent = enabled;
    statDisabled.textContent = disabled;
  }

  function renderTable() {
    if (paymentMethods.length === 0) {
      tbody.innerHTML = '<tr><td colspan="6" class="table-empty">No payment methods configured yet.</td></tr>';
      return;
    }

    tbody.innerHTML = paymentMethods.map(method => `
      <tr>
        <td style="font-weight: 600; color: var(--text-med);">${method.display_order}</td>
        <td>
          <strong style="color: var(--text); font-size: 14px;">${escapeHtml(method.name)}</strong>
        </td>
        <td><span class="badge-code">${escapeHtml(method.code)}</span></td>
        <td>
          <span class="badge ${method.is_enabled === 1 ? 'badge-active' : 'badge-inactive'}">
            ${method.is_enabled === 1 ? 'Enabled' : 'Disabled'}
          </span>
        </td>
        <td>
          <label class="toggle-switch">
            <input type="checkbox" ${method.is_enabled === 1 ? 'checked' : ''} onchange="window.togglePayment(${method.id}, this.checked)">
            <span class="slider"></span>
          </label>
        </td>
        <td>
          <div class="btn-group">
            <button class="btn btn-secondary btn-sm" onclick="window.openEditPayment(${method.id})">Edit</button>
            <button class="btn btn-danger btn-sm" onclick="window.deletePayment(${method.id}, '${escapeHtml(method.name)}')">Delete</button>
          </div>
        </td>
      </tr>
    `).join('');
  }

  window.togglePayment = async function (id, isEnabled) {
    try {
      const res = await fetch(`${API_BASE}/${id}/toggle`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ is_enabled: isEnabled }),
      });
      const data = await res.json();
      if (data.success) {
        window.showToast?.(`Payment method ${isEnabled ? 'enabled' : 'disabled'}.`);
        loadPaymentMethods();
      } else {
        alert(data.message || 'Failed to toggle status');
        loadPaymentMethods();
      }
    } catch (err) {
      console.error(err);
      alert('Error updating payment method');
      loadPaymentMethods();
    }
  };

  window.openEditPayment = function (id) {
    const method = paymentMethods.find(m => m.id === id);
    if (!method) return;

    modalTitle.textContent = 'Edit Payment Method';
    fieldId.value = method.id;
    fieldName.value = method.name;
    fieldCode.value = method.code;
    fieldOrder.value = method.display_order;
    fieldEnabled.checked = method.is_enabled === 1;
    formError.style.display = 'none';
    modal.style.display = 'flex';
  };

  window.deletePayment = async function (id, name) {
    if (!confirm(`Are you sure you want to delete payment method "${name}"?`)) return;

    try {
      const res = await fetch(`${API_BASE}/${id}`, { method: 'DELETE' });
      const data = await res.json();
      if (data.success) {
        window.showToast?.('Payment method deleted successfully.');
        loadPaymentMethods();
      } else {
        alert(data.message || 'Failed to delete payment method.');
      }
    } catch (err) {
      console.error(err);
      alert('Error deleting payment method.');
    }
  };

  function openAddModal() {
    modalTitle.textContent = 'Add Payment Method';
    fieldId.value = '';
    fieldName.value = '';
    fieldCode.value = '';
    fieldOrder.value = paymentMethods.length + 1;
    fieldEnabled.checked = true;
    formError.style.display = 'none';
    modal.style.display = 'flex';
  }

  function closeModal() {
    modal.style.display = 'none';
  }

  async function handleSave() {
    const name = fieldName.value.trim();
    const code = fieldCode.value.trim();
    const displayOrder = parseInt(fieldOrder.value, 10) || 0;
    const isEnabled = fieldEnabled.checked;
    const id = fieldId.value;

    if (!name) {
      formError.textContent = 'Payment method name is required.';
      formError.style.display = 'block';
      return;
    }

    if (!code) {
      formError.textContent = 'System code is required.';
      formError.style.display = 'block';
      return;
    }

    btnSave.disabled = true;
    btnSave.textContent = 'Saving…';
    formError.style.display = 'none';

    try {
      const url = id ? `${API_BASE}/${id}` : API_BASE;
      const method = id ? 'PUT' : 'POST';

      const res = await fetch(url, {
        method,
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name,
          code,
          display_order: displayOrder,
          is_enabled: isEnabled,
        }),
      });

      const data = await res.json();
      if (data.success) {
        closeModal();
        window.showToast?.(id ? 'Payment method updated.' : 'Payment method added.');
        loadPaymentMethods();
      } else {
        formError.textContent = data.message || 'Failed to save payment method.';
        formError.style.display = 'block';
      }
    } catch (err) {
      console.error(err);
      formError.textContent = 'Network error saving payment method.';
      formError.style.display = 'block';
    } finally {
      btnSave.disabled = false;
      btnSave.textContent = 'Save Method';
    }
  }

  // Auto-generate code from name on typing if adding
  fieldName.addEventListener('input', () => {
    if (!fieldId.value) {
      fieldCode.value = fieldName.value.toLowerCase().replace(/[^a-z0-9]/g, '_').replace(/_+/g, '_').substring(0, 30);
    }
  });

  btnAdd.addEventListener('click', openAddModal);
  btnCloseModal.addEventListener('click', closeModal);
  btnCancelModal.addEventListener('click', closeModal);
  btnSave.addEventListener('click', handleSave);

  function escapeHtml(str) {
    if (!str) return '';
    return String(str).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  loadPaymentMethods();
})();
