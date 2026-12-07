/**
 * Super Admin Dashboard Logic — Platform Business Directory & Module Configuration
 */

document.addEventListener('DOMContentLoaded', () => {
  // 1. Enforce authentication
  if (!Auth.requireAuth()) return;

  // 2. Set Admin profile in sidebar
  const admin = Auth.getAdmin();
  if (admin && admin.username) {
    const userDisplay = document.getElementById('usernameDisplay');
    const userAvatar = document.getElementById('userAvatar');
    if (userDisplay) userDisplay.textContent = admin.username;
    if (userAvatar) {
      userAvatar.textContent = admin.username.substring(0, 2).toUpperCase();
    }
  }

  // 3. Sidebar Collapsible Group Toggle
  const navGroupBusinessSettings = document.getElementById('navGroupBusinessSettings');
  if (navGroupBusinessSettings) {
    const groupHeader = navGroupBusinessSettings.querySelector('.sa-nav-group-header');
    if (groupHeader) {
      groupHeader.addEventListener('click', () => {
        navGroupBusinessSettings.classList.toggle('open');
      });
    }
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
  const toastContainer = document.getElementById('toastContainer');

  function escapeHtml(str) {
    if (!str) return '';
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#039;');
  }

  function showToast(message, type = 'success') {
    if (!toastContainer) {
      alert(message);
      return;
    }
    const toast = document.createElement('div');
    toast.className = `sa-toast ${type === 'error' ? 'sa-toast-error' : 'sa-toast-success'}`;
    toast.innerHTML = `
      <i class="fa-solid ${type === 'error' ? 'fa-triangle-exclamation' : 'fa-circle-check'}"></i>
      <span>${escapeHtml(message)}</span>
    `;
    toastContainer.appendChild(toast);
    setTimeout(() => {
      toast.style.transition = 'opacity 0.3s, transform 0.3s';
      toast.style.opacity = '0';
      toast.style.transform = 'translateX(30px)';
      setTimeout(() => toast.remove(), 300);
    }, 4000);
  }

  // 5. Fetch Overview Metrics
  async function loadOverview() {
    try {
      const response = await Auth.fetchWithAuth('/api/superadmin/overview');
      const data = await response.json();
      if (data.success && data.overview) {
        const { total_businesses, active_businesses, inactive_businesses, recent_businesses } = data.overview;
        if (metricTotal) metricTotal.textContent = Number(total_businesses || 0).toLocaleString();
        if (metricActive) metricActive.textContent = Number(active_businesses || 0).toLocaleString();
        if (metricInactive) metricInactive.textContent = Number(inactive_businesses || 0).toLocaleString();
        if (metricRecent) metricRecent.textContent = Number(recent_businesses || 0).toLocaleString();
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
        <td colspan="8" class="empty-state">
          <i class="fa-regular fa-folder-open" style="font-size: 32px; color: #475569; margin-bottom: 10px; display: block;"></i>
          <span>${escapeHtml(message)}</span>
        </td>
      </tr>
    `;
    if (businessCountBadge) businessCountBadge.textContent = '0 businesses';
  }

  // 7. Render Table with Basic Business Details & Actions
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

      return `
        <tr data-row-id="${b.id}" data-business-id="${escapeHtml(b.business_id || '')}">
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

          <!-- Action Buttons Group: View Details & Status Toggle -->
          <td style="text-align: center;">
            <div class="action-buttons-group">
              <button
                class="btn-action btn-view-details"
                data-id="${b.id}"
                data-name="${escapeHtml(b.company_name || b.business_id)}"
                title="View complete business profile and configure modules"
              >
                <i class="fa-solid fa-eye"></i> View Details
              </button>

              <button
                class="btn-action ${toggleClass}"
                data-id="${b.id}"
                data-next="${nextStatus}"
                data-name="${escapeHtml(b.company_name || b.business_id)}"
                title="Change business account status"
              >
                <i class="fa-solid ${toggleIcon}"></i> ${toggleLabel}
              </button>
            </div>
          </td>
        </tr>
      `;
    }).join('');

    tableBody.innerHTML = rowsHtml;

        // Attach click events for View Details button
        tableBody.querySelectorAll('.btn-view-details').forEach((btn) => {
          btn.addEventListener('click', () => {
            const id = btn.getAttribute('data-id');
              const biz = allBusinesses.find((item) => String(item.id) === String(id));
              if (biz) {
                openBusinessDetailsModal(biz);
              }
            });
        });

        // Attach click events for status toggling
          tableBody.querySelectorAll('.btn-action[data-next]').forEach((btn) => {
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
                  await Promise.all([loadOverview(), loadBusinesses()]);
                  showToast(`Status of "${name}" updated to ${next}.`);
                } else {
                  showToast(data.message || 'Failed to update business status.', 'error');
                  renderTable();
                }
              } catch (err) {
                showToast('Network error while updating status.', 'error');
                renderTable();
              }
            });
          });
        }

  // 8. Business Details Modal Logic
  let currentModalBusiness = null;
        const businessDetailsModal = document.getElementById('businessDetailsModal');
        const closeBizModalBtn = document.getElementById('closeBizModalBtn');
        const cancelBizModalBtn = document.getElementById('cancelBizModalBtn');
        const saveBizModulesBtn = document.getElementById('saveBizModulesBtn');

        function populateBusinessModalFields(biz) {
          const modalBizHeaderTitle = document.getElementById('modalBizHeaderTitle');
          const modalBizName = document.getElementById('modalBizName');
          const modalBizId = document.getElementById('modalBizId');
          const modalBizOwner = document.getElementById('modalBizOwner');
          const modalBizEmail = document.getElementById('modalBizEmail');
          const modalBizPhone = document.getElementById('modalBizPhone');
          const modalBizStatus = document.getElementById('modalBizStatus');
          const modalBizIndustry = document.getElementById('modalBizIndustry');
          const modalBizCounts = document.getElementById('modalBizCounts');

          if (modalBizHeaderTitle) {
            modalBizHeaderTitle.textContent = `${biz.company_name || biz.business_name || biz.business_id || 'Business'} — Details`;
          }
          if (modalBizName) modalBizName.textContent = biz.company_name || biz.business_name || 'N/A';
          if (modalBizId) modalBizId.textContent = biz.business_id || 'N/A';
          if (modalBizOwner) modalBizOwner.textContent = biz.owner_name || biz.username || 'N/A';
          if (modalBizEmail) modalBizEmail.textContent = biz.email || 'N/A';
          if (modalBizPhone) modalBizPhone.textContent = biz.phone || 'N/A';

          if (modalBizStatus) {
            const isActive = (biz.status === 'Active');
            modalBizStatus.innerHTML = `
        <span class="badge-pill ${isActive ? 'badge-active' : 'badge-inactive'}">
          <i class="fa-solid ${isActive ? 'fa-circle-check' : 'fa-circle-xmark'}"></i>
          ${escapeHtml(biz.status || 'Unknown')}
        </span>
      `;
          }

          if (modalBizIndustry) modalBizIndustry.textContent = biz.industry || biz.business_type || 'General POS';
          if (modalBizCounts) {
            const terminals = biz.terminal_count || biz.total_terminals || 0;
            const orders = biz.order_count || biz.total_orders || 0;
            modalBizCounts.innerHTML = `
        <span style="color: #38bdf8; font-weight: 700;"><i class="fa-solid fa-desktop"></i> ${terminals} Terminals</span>
        &bull;
        <span style="color: #a78bfa; font-weight: 700;"><i class="fa-solid fa-receipt"></i> ${orders} Orders</span>
      `;
          }

          const modalBizExpirationDate = document.getElementById('modalBizExpirationDate');
          const modalBizRenewalDate = document.getElementById('modalBizRenewalDate');
          if (modalBizExpirationDate) {
            modalBizExpirationDate.value = biz.expiration_date || '';
          }
          if (modalBizRenewalDate) {
            modalBizRenewalDate.value = biz.renewal_date || biz.expiration_date || '';
          }

          // Populate the 7 module toggles (Quick Sale is always enabled and locked)
          const dineInToggle = document.getElementById('modToggleDineIn');
          const quickSaleToggle = document.getElementById('modToggleQuickSale');
          const analyticsToggle = document.getElementById('modToggleAnalytics');
          const printersToggle = document.getElementById('modTogglePrinters');
          const barcodeToggle = document.getElementById('modToggleBarcode');
          const emailToggle = document.getElementById('modToggleEmail');
          const stockToggle = document.getElementById('modToggleStock');
          const smartOrderingToggle = document.getElementById('modToggleSmartOrdering');
          const salesCommissionToggle = document.getElementById('modToggleSalesCommission');

          if (dineInToggle) dineInToggle.checked = Boolean(biz.module_dine_in);
          if (quickSaleToggle) {
            quickSaleToggle.checked = true;
            quickSaleToggle.disabled = true; // Always locked
          }
          if (analyticsToggle) analyticsToggle.checked = Boolean(biz.module_analytics_dashboard);
          if (printersToggle) printersToggle.checked = Boolean(biz.module_printers);
          if (barcodeToggle) barcodeToggle.checked = Boolean(biz.module_barcode);
          if (emailToggle) emailToggle.checked = Boolean(biz.module_email_configuration);
          if (stockToggle) stockToggle.checked = Boolean(biz.module_stock_management);
          if (smartOrderingToggle) smartOrderingToggle.checked = Boolean(biz.module_smart_ordering);
          if (salesCommissionToggle) salesCommissionToggle.checked = Boolean(biz.module_sales_commission);
        }

        async function openBusinessDetailsModal(biz) {
          currentModalBusiness = biz;

          // 1. Populate immediately from local object
          populateBusinessModalFields(biz);

          // 2. Open modal
          if (businessDetailsModal) {
            businessDetailsModal.style.display = 'flex';
          }

          // 3. Fetch latest configuration from server to load previously saved configurations
          try {
            const res = await Auth.fetchWithAuth(`/api/superadmin/businesses/${biz.id}`);
            const data = await res.json();
            if (res.ok && data.success && data.business) {
              currentModalBusiness = data.business;
              const idx = allBusinesses.findIndex((b) => String(b.id) === String(biz.id));
              if (idx !== -1) {
                allBusinesses[idx] = { ...allBusinesses[idx], ...data.business };
              }
              populateBusinessModalFields(data.business);
            }
          } catch (err) {
            console.warn('Could not re-fetch latest business details:', err);
          }
        }

        function closeBusinessDetailsModal() {
          if (businessDetailsModal) {
            businessDetailsModal.style.display = 'none';
          }
          currentModalBusiness = null;
        }

        if (closeBizModalBtn) {
          closeBizModalBtn.addEventListener('click', closeBusinessDetailsModal);
        }

        if (cancelBizModalBtn) {
          cancelBizModalBtn.addEventListener('click', closeBusinessDetailsModal);
        }

        if (businessDetailsModal) {
          businessDetailsModal.addEventListener('click', (e) => {
            if (e.target === businessDetailsModal) {
              closeBusinessDetailsModal();
            }
          });
        }

        document.addEventListener('keydown', (e) => {
          if (e.key === 'Escape' && businessDetailsModal && businessDetailsModal.style.display !== 'none') {
            closeBusinessDetailsModal();
          }
        });

        // Save Module Configuration from Business Details View
        if (saveBizModulesBtn) {
          saveBizModulesBtn.addEventListener('click', async () => {
            if (!currentModalBusiness) return;
            const id = currentModalBusiness.id;
            const name = currentModalBusiness.company_name || currentModalBusiness.business_name || currentModalBusiness.business_id;

            const payload = {
              module_dine_in: Boolean(document.getElementById('modToggleDineIn')?.checked),
              module_quick_sale: true, // Always enabled and locked
              module_analytics_dashboard: Boolean(document.getElementById('modToggleAnalytics')?.checked),
              module_printers: Boolean(document.getElementById('modTogglePrinters')?.checked),
              module_barcode: Boolean(document.getElementById('modToggleBarcode')?.checked),
              module_email_configuration: Boolean(document.getElementById('modToggleEmail')?.checked),
              module_stock_management: Boolean(document.getElementById('modToggleStock')?.checked),
              module_smart_ordering: Boolean(document.getElementById('modToggleSmartOrdering')?.checked),
              module_sales_commission: Boolean(document.getElementById('modToggleSalesCommission')?.checked),
            };

            saveBizModulesBtn.disabled = true;
            const originalContent = saveBizModulesBtn.innerHTML;
            saveBizModulesBtn.innerHTML = `<span class="spinner" style="width: 12px; height: 12px; border-width: 1.5px;"></span> Saving...`;

            try {
              const res = await Auth.fetchWithAuth(`/api/superadmin/businesses/${id}/modules`, {
                method: 'PATCH',
                body: JSON.stringify(payload),
              });

              const data = await res.json();
              if (res.ok && data.success) {
                // Update in-memory state so subsequent opens and operations preserve selections
                const biz = allBusinesses.find((item) => String(item.id) === String(id));
                if (biz) {
                  biz.module_dine_in = payload.module_dine_in;
                  biz.module_quick_sale = true;
                  biz.module_analytics_dashboard = payload.module_analytics_dashboard;
                  biz.module_printers = payload.module_printers;
                  biz.module_barcode = payload.module_barcode;
                  biz.module_email_configuration = payload.module_email_configuration;
                  biz.module_stock_management = payload.module_stock_management;
                  biz.module_smart_ordering = payload.module_smart_ordering;
                  biz.module_sales_commission = payload.module_sales_commission;
                }
                if (currentModalBusiness) {
                  currentModalBusiness.module_dine_in = payload.module_dine_in;
                  currentModalBusiness.module_quick_sale = true;
                  currentModalBusiness.module_analytics_dashboard = payload.module_analytics_dashboard;
                  currentModalBusiness.module_printers = payload.module_printers;
                  currentModalBusiness.module_barcode = payload.module_barcode;
                  currentModalBusiness.module_email_configuration = payload.module_email_configuration;
                  currentModalBusiness.module_stock_management = payload.module_stock_management;
                  currentModalBusiness.module_smart_ordering = payload.module_smart_ordering;
                  currentModalBusiness.module_sales_commission = payload.module_sales_commission;
                }

                showToast(`Module configuration for "${name}" saved successfully!`);
                // Main overview is intentionally not re-rendered/reloaded unnecessarily
              } else {
                showToast(data.message || 'Failed to save module configuration.', 'error');
              }
            } catch (err) {
              showToast('Network error while saving module configuration.', 'error');
            } finally {
              saveBizModulesBtn.disabled = false;
              saveBizModulesBtn.innerHTML = originalContent;
            }
          });
        }

        // Update Expiration Date from Business Details View
        const btnUpdateExpirationDate = document.getElementById('btnUpdateExpirationDate');
        if (btnUpdateExpirationDate) {
          btnUpdateExpirationDate.addEventListener('click', async () => {
            if (!currentModalBusiness) return;
            const id = currentModalBusiness.id;
            const modalBizExpirationDate = document.getElementById('modalBizExpirationDate');
            const expVal = modalBizExpirationDate?.value;

            if (!expVal) {
              showToast('Please select a valid expiration date.', 'error');
              return;
            }

            btnUpdateExpirationDate.disabled = true;
            const origHtml = btnUpdateExpirationDate.innerHTML;
            btnUpdateExpirationDate.innerHTML = `<span class="spinner" style="width: 12px; height: 12px; border-width: 1.5px;"></span>`;

            try {
              const res = await Auth.fetchWithAuth(`/api/superadmin/businesses/${id}/renewal`, {
                method: 'PATCH',
                body: JSON.stringify({ expiration_date: expVal }),
              });

              const data = await res.json();
              if (res.ok && data.success) {
                if (modalBizExpirationDate) {
                  modalBizExpirationDate.value = data.expiration_date;
                }
                if (currentModalBusiness) {
                  currentModalBusiness.expiration_date = data.expiration_date;
                }
                const biz = allBusinesses.find((item) => String(item.id) === String(id));
                if (biz) {
                  biz.expiration_date = data.expiration_date;
                }
                showToast('License expiration date updated successfully!');
              } else {
                showToast(data.message || 'Failed to update expiration date.', 'error');
              }
            } catch (err) {
              showToast('Network error while updating expiration date.', 'error');
            } finally {
              btnUpdateExpirationDate.disabled = false;
              btnUpdateExpirationDate.innerHTML = origHtml;
            }
          });
        }

        // Update Renewal Date from Business Details View
        const btnUpdateRenewalDate = document.getElementById('btnUpdateRenewalDate');
        if (btnUpdateRenewalDate) {
          btnUpdateRenewalDate.addEventListener('click', async () => {
            if (!currentModalBusiness) return;
            const id = currentModalBusiness.id;
            const modalBizRenewalDate = document.getElementById('modalBizRenewalDate');
            const modalBizExpirationDate = document.getElementById('modalBizExpirationDate');
            const renewalVal = modalBizRenewalDate?.value;

            if (!renewalVal) {
              showToast('Please select a valid renewal date.', 'error');
              return;
            }

            btnUpdateRenewalDate.disabled = true;
            const origHtml = btnUpdateRenewalDate.innerHTML;
            btnUpdateRenewalDate.innerHTML = `<span class="spinner" style="width: 12px; height: 12px; border-width: 1.5px;"></span>`;

            try {
              const res = await Auth.fetchWithAuth(`/api/superadmin/businesses/${id}/renewal`, {
                method: 'PATCH',
                body: JSON.stringify({ renewal_date: renewalVal }),
              });

              const data = await res.json();
              if (res.ok && data.success) {
                if (modalBizExpirationDate) {
                  modalBizExpirationDate.textContent = data.expiration_date;
                }
                if (currentModalBusiness) {
                  currentModalBusiness.renewal_date = data.renewal_date;
                  currentModalBusiness.expiration_date = data.expiration_date;
                }
                const biz = allBusinesses.find((item) => String(item.id) === String(id));
                if (biz) {
                  biz.renewal_date = data.renewal_date;
                  biz.expiration_date = data.expiration_date;
                }
                showToast('License renewal date updated successfully!');
              } else {
                showToast(data.message || 'Failed to update renewal date.', 'error');
              }
            } catch (err) {
              showToast('Network error while updating renewal date.', 'error');
            } finally {
              btnUpdateRenewalDate.disabled = false;
              btnUpdateRenewalDate.innerHTML = origHtml;
            }
          });
        }

        // 8. Event Listeners for Filters & Refresh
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
