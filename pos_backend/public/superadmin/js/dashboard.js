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

  // 3. Setup Navbar Actions & Email Settings Modal
  const businessSettingsBtn = document.getElementById('businessSettingsBtn');
  const emailSettingsModal = document.getElementById('emailSettingsModal');
  const closeEmailModalBtn = document.getElementById('closeEmailModalBtn');
  const cancelEmailModalBtn = document.getElementById('cancelEmailModalBtn');
  const emailBusinessSelect = document.getElementById('emailBusinessSelect');
  const emailSettingsForm = document.getElementById('emailSettingsForm');
  const emailAlertBox = document.getElementById('emailAlertBox');
  const emailAlertMsg = document.getElementById('emailAlertMsg');
  const oauthStatusBadge = document.getElementById('oauthStatusBadge');
  const oauthLastTested = document.getElementById('oauthLastTested');
  const senderEmailInput = document.getElementById('senderEmailInput');
  const clientIdInput = document.getElementById('clientIdInput');
  const clientSecretInput = document.getElementById('clientSecretInput');
  const secretStatusHint = document.getElementById('secretStatusHint');
  const redirectUriDisplay = document.getElementById('redirectUriDisplay');
  const copyRedirectUriBtn = document.getElementById('copyRedirectUriBtn');
  const copyBtnText = document.getElementById('copyBtnText');
  const connectGmailBtn = document.getElementById('connectGmailBtn');
  const testEmailBtn = document.getElementById('testEmailBtn');
  const saveEmailConfigBtn = document.getElementById('saveEmailConfigBtn');

  // Set accurate current host for Redirect URI display
  if (redirectUriDisplay) {
    redirectUriDisplay.value = `${window.location.origin}/api/superadmin/email-settings/oauth/callback`;
  }

  function showEmailAlert(msg, isError = false) {
    if (!emailAlertBox || !emailAlertMsg) return;
    emailAlertBox.className = `alert ${isError ? 'alert-danger' : 'alert-success'}`;
    emailAlertMsg.textContent = msg;
    emailAlertBox.style.display = 'flex';
  }

  function hideEmailAlert() {
    if (emailAlertBox) emailAlertBox.style.display = 'none';
  }

  function openEmailModal() {
    if (!emailSettingsModal) return;
    hideEmailAlert();

    // Populate business options
    if (emailBusinessSelect) {
      const prevVal = emailBusinessSelect.value;
      emailBusinessSelect.innerHTML = '<option value="">-- Select a business --</option>' +
        allBusinesses.map((b) => {
          const name = b.company_name || b.business_name || `Business ${b.business_id}`;
          return `<option value="${escapeHtml(b.business_id)}">${escapeHtml(name)} (ID: ${escapeHtml(b.business_id)})</option>`;
        }).join('');

      if (prevVal && allBusinesses.some((b) => b.business_id === prevVal)) {
        emailBusinessSelect.value = prevVal;
      } else if (allBusinesses.length > 0) {
        emailBusinessSelect.value = allBusinesses[0].business_id;
      }

      if (emailBusinessSelect.value) {
        loadBusinessEmailSettings(emailBusinessSelect.value);
      }
    }

    emailSettingsModal.style.display = 'flex';
  }

  function closeEmailModal() {
    if (emailSettingsModal) emailSettingsModal.style.display = 'none';
  }

  async function loadBusinessEmailSettings(businessId) {
    if (!businessId) return;
    hideEmailAlert();

    try {
      const res = await Auth.fetchWithAuth(`/api/superadmin/email-settings/${encodeURIComponent(businessId)}`);
      const data = await res.json();

      if (res.ok && data.success && data.settings) {
        const s = data.settings;
        if (senderEmailInput) senderEmailInput.value = s.sender_email || '';
        if (clientIdInput) clientIdInput.value = s.client_id || '';
        if (clientSecretInput) {
          clientSecretInput.value = '';
          clientSecretInput.placeholder = s.client_secret_configured
            ? '•••••••••••••••• (Encrypted on server)'
            : 'Enter Google Client Secret';
        }

        if (secretStatusHint) {
          if (s.client_secret_configured) {
            secretStatusHint.innerHTML = '<span style="color: #34d399;"><i class="fa-solid fa-lock"></i> Client Secret is configured and encrypted.</span> Leave blank to keep existing.';
          } else {
            secretStatusHint.textContent = 'Encrypted with AES-256-GCM. Never exposed in API responses.';
          }
        }

        if (oauthStatusBadge) {
          if (s.is_connected) {
            oauthStatusBadge.className = 'badge-pill badge-active';
            oauthStatusBadge.innerHTML = '<i class="fa-solid fa-circle-check"></i> Connected — Ready to Send';
            if (testEmailBtn) testEmailBtn.disabled = false;
          } else {
            oauthStatusBadge.className = 'badge-pill badge-inactive';
            oauthStatusBadge.innerHTML = '<i class="fa-solid fa-circle-xmark"></i> Not Connected';
            if (testEmailBtn) testEmailBtn.disabled = true;
          }
        }

        if (oauthLastTested) {
          if (s.last_tested_at) {
            const d = new Date(s.last_tested_at);
            oauthLastTested.textContent = `Last verified: ${d.toLocaleString()}`;
          } else {
            oauthLastTested.textContent = 'Last verified: Never';
          }
        }
      }
    } catch (err) {
      console.error('Failed to load email settings:', err);
      showEmailAlert('Failed to load email settings for selected business.', true);
    }
  }

  if (businessSettingsBtn) {
    businessSettingsBtn.addEventListener('click', openEmailModal);
  }

  if (closeEmailModalBtn) closeEmailModalBtn.addEventListener('click', closeEmailModal);
  if (cancelEmailModalBtn) cancelEmailModalBtn.addEventListener('click', closeEmailModal);

  // Close modal when clicking on backdrop
  if (emailSettingsModal) {
    emailSettingsModal.addEventListener('click', (e) => {
      if (e.target === emailSettingsModal) closeEmailModal();
    });
  }

  if (emailBusinessSelect) {
    emailBusinessSelect.addEventListener('change', (e) => {
      loadBusinessEmailSettings(e.target.value);
    });
  }

  // Copy redirect URI
  if (copyRedirectUriBtn && redirectUriDisplay) {
    copyRedirectUriBtn.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(redirectUriDisplay.value);
        if (copyBtnText) copyBtnText.textContent = 'Copied!';
        setTimeout(() => {
          if (copyBtnText) copyBtnText.textContent = 'Copy';
        }, 2000);
      } catch (_) {
        redirectUriDisplay.select();
        document.execCommand('copy');
        if (copyBtnText) copyBtnText.textContent = 'Copied!';
        setTimeout(() => {
          if (copyBtnText) copyBtnText.textContent = 'Copy';
        }, 2000);
      }
    });
  }

  // Save Credentials Form
  if (emailSettingsForm) {
    emailSettingsForm.addEventListener('submit', async (e) => {
      e.preventDefault();
      hideEmailAlert();

      const business_id = emailBusinessSelect ? emailBusinessSelect.value : '';
      const sender_email = senderEmailInput ? senderEmailInput.value.trim() : '';
      const client_id = clientIdInput ? clientIdInput.value.trim() : '';
      const client_secret = clientSecretInput ? clientSecretInput.value.trim() : '';

      if (!business_id) {
        showEmailAlert('Please select a target business.', true);
        return;
      }

      if (saveEmailConfigBtn) {
        saveEmailConfigBtn.disabled = true;
        saveEmailConfigBtn.innerHTML = '<span class="spinner" style="width: 14px; height: 14px; border-width: 2px;"></span> Saving...';
      }

      try {
        const res = await Auth.fetchWithAuth('/api/superadmin/email-settings', {
          method: 'POST',
          body: JSON.stringify({
            business_id,
            sender_email,
            client_id,
            client_secret,
          }),
        });

        const data = await res.json();
        if (res.ok && data.success) {
          showEmailAlert(data.message || 'Credentials saved successfully!', false);
          await loadBusinessEmailSettings(business_id);
        } else {
          showEmailAlert(data.message || 'Failed to save email configuration.', true);
        }
      } catch (err) {
        showEmailAlert('Network error while saving email configuration.', true);
      } finally {
        if (saveEmailConfigBtn) {
          saveEmailConfigBtn.disabled = false;
          saveEmailConfigBtn.innerHTML = '<i class="fa-solid fa-floppy-disk"></i> <span>Save Credentials</span>';
        }
      }
    });
  }

  // Connect Gmail (Google OAuth2 popup)
  if (connectGmailBtn) {
    connectGmailBtn.addEventListener('click', () => {
      const businessId = emailBusinessSelect ? emailBusinessSelect.value : '';
      if (!businessId) {
        showEmailAlert('Please select a business first.', true);
        return;
      }
      if (!clientIdInput || !clientIdInput.value.trim()) {
        showEmailAlert('Please enter and save Google Client ID before connecting.', true);
        return;
      }

      const url = `/api/superadmin/email-settings/oauth/connect?business_id=${encodeURIComponent(businessId)}`;
      const width = 600;
      const height = 700;
      const left = (window.screen.width - width) / 2;
      const top = (window.screen.height - height) / 2;

      window.open(
        url,
        'GoogleOAuthConsent',
        `width=${width},height=${height},top=${top},left=${left},status=no,toolbar=no,menubar=no`
      );
    });
  }

  // Listen for OAuth completion from popup
  window.addEventListener('message', (event) => {
    if (event.data && event.data.type === 'GMAIL_CONNECTED') {
      const bizId = event.data.business_id;
      if (emailBusinessSelect && emailBusinessSelect.value === bizId) {
        loadBusinessEmailSettings(bizId);
      }
      showEmailAlert('Gmail account authorized and connected successfully!', false);
    }
  });

  // Test Email Action
  if (testEmailBtn) {
    testEmailBtn.addEventListener('click', async () => {
      const businessId = emailBusinessSelect ? emailBusinessSelect.value : '';
      if (!businessId) {
        showEmailAlert('Please select a business.', true);
        return;
      }

      const defaultRecipient = senderEmailInput ? senderEmailInput.value : '';
      const testRecipient = prompt('Enter recipient email address for test verification:', defaultRecipient);
      if (!testRecipient || !testRecipient.trim()) return;

      testEmailBtn.disabled = true;
      testEmailBtn.innerHTML = '<span class="spinner" style="width: 12px; height: 12px; border-width: 1.5px;"></span> Sending...';

      try {
        const res = await Auth.fetchWithAuth('/api/superadmin/email-settings/test', {
          method: 'POST',
          body: JSON.stringify({
            business_id: businessId,
            test_recipient: testRecipient.trim(),
          }),
        });

        const data = await res.json();
        if (res.ok && data.success) {
          showEmailAlert(data.message || 'Test email delivered successfully!', false);
          await loadBusinessEmailSettings(businessId);
        } else {
          showEmailAlert(data.message || 'Test email failed. Please re-check OAuth authorization.', true);
        }
      } catch (err) {
        showEmailAlert('Network error while attempting test email dispatch.', true);
      } finally {
        testEmailBtn.disabled = false;
        testEmailBtn.innerHTML = '<i class="fa-solid fa-paper-plane"></i> <span>Test Email</span>';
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
