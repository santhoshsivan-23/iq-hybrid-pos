/**
 * Super Admin Dashboard Logic
 */

document.addEventListener('DOMContentLoaded', () => {
  // 1. Enforce authentication
  if (!Auth.requireAuth()) return;

  // 2. Set Admin profile in top navbar
  const admin = Auth.getAdmin();
  if (admin && admin.username) {
    const userDisplay = document.getElementById('usernameDisplay');
    const userAvatar = document.getElementById('userAvatar');
    if (userDisplay) userDisplay.textContent = admin.username;
    if (userAvatar) {
      userAvatar.textContent = admin.username.substring(0, 2).toUpperCase();
    }
  }

  // 3. Setup Navbar Dropdown for Business Settings
  const businessSettingsBtn = document.getElementById('businessSettingsBtn');
  const businessSettingsDropdown = document.getElementById('businessSettingsDropdown');
  if (businessSettingsBtn && businessSettingsDropdown) {
    businessSettingsBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      businessSettingsDropdown.classList.toggle('active');
    });
    document.addEventListener('click', (e) => {
      if (!businessSettingsDropdown.contains(e.target)) {
        businessSettingsDropdown.classList.remove('active');
      }
    });
  }


  const logoutBtn = document.getElementById('logoutBtn');
  if (logoutBtn) {
    logoutBtn.addEventListener('click', () => {
      if (confirm('Are you sure you want to log out of the Super Admin portal?')) {
        Auth.logout();
      }
    });
  }

  // 4. State

  let allBusinesses = [];

  // DOM elements
  const metricTotal = document.getElementById('metricTotal');
  const metricActive = document.getElementById('metricActive');
  const metricInactive = document.getElementById('metricInactive');
  const metricRecent = document.getElementById('metricRecent');
  const tableBody = document.getElementById('businessesTableBody');
  const searchInput = document.getElementById('searchInput');
  const statusFilter = document.getElementById('statusFilter');
  const refreshBtn = document.getElementById('refreshBtn');
  const refreshIcon = document.getElementById('refreshIcon');
  const businessCountBadge = document.getElementById('businessCountBadge');

  function escapeHtml(str) {
    if (!str) return '';
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#039;');
  }

  // 5. Fetch Overview Metrics
  async function loadOverview() {
    try {
      const response = await Auth.fetchWithAuth('/api/superadmin/overview');
      const data = await response.json();
      if (data.success && data.overview) {
        const { total_businesses, active_businesses, inactive_businesses, recent_businesses } = data.overview;
        metricTotal.textContent = Number(total_businesses || 0).toLocaleString();
        metricActive.textContent = Number(active_businesses || 0).toLocaleString();
        metricInactive.textContent = Number(inactive_businesses || 0).toLocaleString();
        metricRecent.textContent = Number(recent_businesses || 0).toLocaleString();
      }
    } catch (err) {
      console.error('Failed to load metrics:', err);
    }
  }

  // 6. Fetch Businesses Data
  async function loadBusinesses() {
    try {
      const response = await Auth.fetchWithAuth('/api/superadmin/businesses');
      const data = await response.json();
      if (data.success && Array.isArray(data.businesses)) {
        allBusinesses = data.businesses;
        renderTable();
      } else {
        renderEmptyState('Failed to load businesses from server.');
      }
    } catch (err) {
      console.error('Failed to load businesses:', err);
      renderEmptyState('Could not connect to database server.');
    }
  }

  function renderEmptyState(message = 'No businesses found matching criteria.') {
    tableBody.innerHTML = `
      <tr>
        <td colspan="9" class="empty-state">
          <i class="fa-regular fa-folder-open" style="font-size: 32px; color: #475569; margin-bottom: 10px; display: block;"></i>
          <span>${escapeHtml(message)}</span>
        </td>
      </tr>
    `;
    if (businessCountBadge) businessCountBadge.textContent = '0 businesses';
  }

  // 7. Render Table with Filters
  function renderTable() {
    const query = (searchInput.value || '').trim().toLowerCase();
    const filter = (statusFilter.value || 'all');

    const filtered = allBusinesses.filter((b) => {
      const matchStatus = filter === 'all' || (b.status && b.status.toLowerCase() === filter.toLowerCase());
      if (!matchStatus) return false;

      if (!query) return true;

      const name = (b.company_name || '').toLowerCase();
      const bizId = (b.business_id || '').toLowerCase();
      const owner = (b.owner_name || '').toLowerCase();
      const email = (b.email || '').toLowerCase();
      const industry = (b.industry || '').toLowerCase();

      return (
        name.includes(query) ||
        bizId.includes(query) ||
        owner.includes(query) ||
        email.includes(query) ||
        industry.includes(query)
      );
    });

    if (businessCountBadge) {
      businessCountBadge.textContent = `${filtered.length} of ${allBusinesses.length} businesses`;
    }

    if (filtered.length === 0) {
      renderEmptyState();
      return;
    }

    const rowsHtml = filtered.map((b) => {
      const statusClass = (b.status === 'Active') ? 'badge-active' : 'badge-inactive';
      const statusIcon = (b.status === 'Active') ? 'fa-circle-check' : 'fa-circle-xmark';
      const toggleClass = (b.status === 'Active') ? 'btn-action-deactivate' : 'btn-action-activate';
      const toggleLabel = (b.status === 'Active') ? 'Deactivate' : 'Activate';
      const toggleIcon = (b.status === 'Active') ? 'fa-pause' : 'fa-play';
      const nextStatus = (b.status === 'Active') ? 'Inactive' : 'Active';

      let formattedDate = 'N/A';
      if (b.created_at) {
        try {
          const d = new Date(b.created_at);
          formattedDate = d.toLocaleDateString('en-US', {
            year: 'numeric',
            month: 'short',
            day: 'numeric',
          });
        } catch (_) {
          formattedDate = b.created_at;
        }
      }

      return `
        <tr>
          <td>
            <span class="biz-id-tag">${escapeHtml(b.business_id || 'N/A')}</span>
          </td>
          <td>
            <div class="biz-name-cell">
              <i class="fa-solid fa-store" style="color: #64748b; font-size: 13px;"></i>
              <span>${escapeHtml(b.company_name || 'Unnamed Business')}</span>
            </div>
          </td>
          <td>
            <span style="font-size: 12.5px; color: #cbd5e1;">${escapeHtml(b.industry || 'General POS')}</span>
          </td>
          <td>
            <div>
              <div style="font-weight: 600; color: #f8fafc;">${escapeHtml(b.owner_name || 'N/A')}</div>
              <div style="font-size: 11.5px; color: #94a3b8; margin-top: 2px;">
                ${escapeHtml(b.email || '')} ${b.phone ? `&bull; ${escapeHtml(b.phone)}` : ''}
              </div>
            </div>
          </td>
          <td style="text-align: center;">
            <span class="stat-pill" style="justify-content: center; font-weight: 700; color: #38bdf8;">
              <i class="fa-solid fa-desktop"></i> ${b.terminal_count || 0}
            </span>
          </td>
          <td style="text-align: center;">
            <span class="stat-pill" style="justify-content: center; font-weight: 700; color: #a78bfa;">
              <i class="fa-solid fa-receipt"></i> ${b.order_count || 0}
            </span>
          </td>
          <td>
            <span class="badge-pill ${statusClass}">
              <i class="fa-solid ${statusIcon}"></i> ${escapeHtml(b.status || 'Unknown')}
            </span>
          </td>
          <td style="font-size: 12px; color: #94a3b8;">
            ${formattedDate}
          </td>
          <td style="text-align: center;">
            <button
              class="btn-action ${toggleClass}"
              data-id="${b.id}"
              data-next="${nextStatus}"
              data-name="${escapeHtml(b.company_name || b.business_id)}"
            >
              <i class="fa-solid ${toggleIcon}"></i> ${toggleLabel}
            </button>
          </td>
        </tr>
      `;
    }).join('');

    tableBody.innerHTML = rowsHtml;

    // Attach click events for status toggling
    tableBody.querySelectorAll('.btn-action').forEach((btn) => {
      btn.addEventListener('click', async (e) => {
        const id = btn.getAttribute('data-id');
        const next = btn.getAttribute('data-next');
        const name = btn.getAttribute('data-name');

        if (!confirm(`Are you sure you want to set status of "${name}" to ${next}?`)) {
          return;
        }

        btn.disabled = true;
        btn.innerHTML = `<span class="spinner" style="width: 12px; height: 12px; border-width: 1.5px;"></span> Updating...`;

        try {
          const res = await Auth.fetchWithAuth(`/api/superadmin/businesses/${id}/status`, {
            method: 'PATCH',
            body: JSON.stringify({ status: next }),
          });

          const data = await res.json();
          if (res.ok && data.success) {
            // Refresh table and metrics
            await Promise.all([loadOverview(), loadBusinesses()]);
          } else {
            alert(data.message || 'Failed to update business status.');
            renderTable();
          }
        } catch (err) {
          alert('Network error while updating status.');
          renderTable();
        }
      });
    });
  }

  // 8. Event Listeners for Filters
  if (searchInput) {
    searchInput.addEventListener('input', () => {
      renderTable();
    });
  }

  if (statusFilter) {
    statusFilter.addEventListener('change', () => {
      renderTable();
    });
  }

  if (refreshBtn) {
    refreshBtn.addEventListener('click', async () => {
      if (refreshIcon) refreshIcon.classList.add('fa-spin');
      await Promise.all([loadOverview(), loadBusinesses()]);
      setTimeout(() => {
        if (refreshIcon) refreshIcon.classList.remove('fa-spin');
      }, 500);
    });
  }

  // Initial Data Load
  loadOverview();
  loadBusinesses();
});
