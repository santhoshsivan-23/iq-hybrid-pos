/**
 * Smart Ordering Banner, Landing & Logo Image Management · Admin Panel
 */
(function () {
  'use strict';

  var user = Portal.initPage('smart-ordering-banners');
  if (!user) return;

  var toast = Portal.toast;
  var escapeHtml = Portal.escapeHtml;
  var formatDate = Portal.formatDate;
  var confirmAction = Portal.confirmAction;

  // DOM Elements - Upload Form
  var uploadForm = document.getElementById('upload-form');
  var imageTypeSelect = document.getElementById('image-type-select');
  var imageTitleInput = document.getElementById('image-title-input');
  var ruleTipText = document.getElementById('rule-tip-text');
  var dropzone = document.getElementById('image-dropzone');
  var fileInput = document.getElementById('image-file-input');
  var previewBox = document.getElementById('preview-box');
  var previewImg = document.getElementById('preview-img');
  var previewClearBtn = document.getElementById('preview-clear-btn');
  var uploadSubmitBtn = document.getElementById('upload-submit-btn');

  // DOM Elements - Summary
  var sumLandingThumb = document.getElementById('sum-landing-thumb');
  var sumLandingTitle = document.getElementById('sum-landing-title');
  var sumLandingBadge = document.getElementById('sum-landing-badge');
  var sumLogoThumb = document.getElementById('sum-logo-thumb');
  var sumLogoTitle = document.getElementById('sum-logo-title');
  var sumLogoBadge = document.getElementById('sum-logo-badge');
  var sumBannersThumb = document.getElementById('sum-banners-thumb');
  var sumBannersCount = document.getElementById('sum-banners-count');
  var sumBannersBadge = document.getElementById('sum-banners-badge');

  // DOM Elements - Tabs & Gallery
  var tabButtons = document.querySelectorAll('.tab-btn');
  var countAll = document.getElementById('count-all');
  var countLanding = document.getElementById('count-landing');
  var countBanner = document.getElementById('count-banner');
  var countLogo = document.getElementById('count-logo');
  var refreshBtn = document.getElementById('refresh-btn');
  var imageGrid = document.getElementById('image-grid');

  var allImages = [];
  var currentFilter = 'all';
  var selectedFile = null;
  var previewUrl = null;

  // ── Guidance Tip on Type Change ───────────────────────────
  var RULE_TIPS = {
    landing:
      '<strong>Landing Image:</strong> Only one Landing Image can be active at a time. Uploading a new landing image will automatically activate it and deactivate any previously active landing image.',
    banner:
      '<strong>Banner Images:</strong> Multiple banner images can be active simultaneously to form an auto-scrolling customer carousel.',
    logo:
      '<strong>Restaurant Logo:</strong> Displayed below the top 20% on the customer landing page with stylish rounded corners.',
  };

  function updateGuidanceTip() {
    var type = imageTypeSelect.value;
    if (ruleTipText && RULE_TIPS[type]) {
      ruleTipText.innerHTML = RULE_TIPS[type];
    }
    if (previewBox) {
      if (type === 'logo') {
        previewBox.classList.add('logo-preview-box');
      } else {
        previewBox.classList.remove('logo-preview-box');
      }
    }
  }

  imageTypeSelect.addEventListener('change', updateGuidanceTip);

  // ── Drag & Drop & File Picker ─────────────────────────────
  dropzone.addEventListener('click', function () {
    fileInput.click();
  });

  dropzone.addEventListener('dragover', function (e) {
    e.preventDefault();
    dropzone.classList.add('dragover');
  });

  dropzone.addEventListener('dragleave', function () {
    dropzone.classList.remove('dragover');
  });

  dropzone.addEventListener('drop', function (e) {
    e.preventDefault();
    dropzone.classList.remove('dragover');
    if (e.dataTransfer.files && e.dataTransfer.files.length > 0) {
      handleFileSelected(e.dataTransfer.files[0]);
    }
  });

  fileInput.addEventListener('change', function () {
    if (fileInput.files && fileInput.files.length > 0) {
      handleFileSelected(fileInput.files[0]);
    }
  });

  function handleFileSelected(file) {
    if (!file) return;

    var validTypes = [
      'image/png',
      'image/jpeg',
      'image/jpg',
      'image/webp',
      'image/gif',
      'image/svg+xml',
    ];

    if (!validTypes.includes(file.type.toLowerCase())) {
      toast('Please select a PNG, JPG, WEBP, GIF, or SVG image file.', 'error');
      return;
    }

    if (file.size > 10 * 1024 * 1024) {
      toast('Image file exceeds 10 MB limit.', 'error');
      return;
    }

    selectedFile = file;

    if (previewUrl) {
      URL.revokeObjectURL(previewUrl);
    }
    previewUrl = URL.createObjectURL(file);
    previewImg.src = previewUrl;

    dropzone.style.display = 'none';
    previewBox.style.display = 'flex';
    uploadSubmitBtn.disabled = false;
    updateGuidanceTip();
  }

  function clearSelectedFile() {
    selectedFile = null;
    fileInput.value = '';
    if (previewUrl) {
      URL.revokeObjectURL(previewUrl);
      previewUrl = null;
    }
    previewImg.src = '';
    previewBox.style.display = 'none';
    dropzone.style.display = 'flex';
    uploadSubmitBtn.disabled = true;
  }

  previewClearBtn.addEventListener('click', function (e) {
    e.stopPropagation();
    clearSelectedFile();
  });

  // ── Form Upload Submission ────────────────────────────────
  uploadForm.addEventListener('submit', function (e) {
    e.preventDefault();

    if (!selectedFile) {
      toast('Please select an image file to upload.', 'error');
      return;
    }

    var type = imageTypeSelect.value;
    var title = imageTitleInput.value.trim();

    var locErr = uploadLocPicker ? uploadLocPicker.validate() : null;
    if (locErr) {
      toast(locErr, 'error');
      return;
    }
    var selectedLocIds = uploadLocPicker ? uploadLocPicker.getSelectedIds() : [];

    var formData = new FormData();
    formData.append('image', selectedFile);
    formData.append('image_type', type);
    if (title) {
      formData.append('title', title);
    }
    if (selectedLocIds.length > 0) {
      formData.append('location_ids', JSON.stringify(selectedLocIds));
      formData.append('location_id', String(selectedLocIds[0]));
    }

    var originalBtnText = uploadSubmitBtn.innerHTML;
    uploadSubmitBtn.disabled = true;
    uploadSubmitBtn.innerHTML = '<span>⏳</span> Uploading…';

    Portal.Api.uploadFormData('/api/smart-order/images', formData)
      .then(function (data) {
        toast(data.message || 'Image uploaded successfully.', 'success');
        clearSelectedFile();
        imageTitleInput.value = '';
        loadAllData();
      })
      .catch(function (err) {
        toast(err.message || 'Image upload failed. Please try again.', 'error');
      })
      .finally(function () {
        uploadSubmitBtn.disabled = !selectedFile;
        uploadSubmitBtn.innerHTML = originalBtnText;
      });
  });

  // ── Fetch All Images & Active Assets ──────────────────────
  function loadAllData() {
    Promise.all([
      Portal.Api.get('/api/smart-order/images'),
      Portal.Api.get('/api/smart-order/display-assets'),
    ])
      .then(function (results) {
        var imagesRes = results[0];
        var displayRes = results[1];

        allImages = imagesRes.images || [];
        updateSummary(displayRes);
        updateCounts();
        renderGallery();
      })
      .catch(function (err) {
        toast('Failed to load images: ' + (err.message || 'Network error'), 'error');
      });
  }

  function updateSummary(displayData) {
    // 1. Landing Image Summary
    if (displayData && displayData.landing_image) {
      var l = displayData.landing_image;
      sumLandingThumb.innerHTML = '<img src="' + escapeHtml(l.full_url || l.image_url) + '" alt="Landing Image" />';
      sumLandingTitle.textContent = l.title || 'Landing Background';
      sumLandingBadge.textContent = 'Active (Live)';
      sumLandingBadge.className = 'summary-tag active';
    } else {
      sumLandingThumb.innerHTML = '<span style="font-size: 24px; opacity: 0.4;">🏞️</span>';
      sumLandingTitle.textContent = 'No Active Landing Image';
      sumLandingBadge.textContent = 'Inactive';
      sumLandingBadge.className = 'summary-tag empty';
    }

    // 2. Logo Summary
    if (displayData && displayData.logo) {
      var lg = displayData.logo;
      sumLogoThumb.innerHTML = '<img src="' + escapeHtml(lg.full_url || lg.image_url) + '" alt="Logo" />';
      sumLogoTitle.textContent = lg.title || 'Brand Logo';
      sumLogoBadge.textContent = 'Active (Live)';
      sumLogoBadge.className = 'summary-tag active';
    } else {
      sumLogoThumb.innerHTML = '<span style="font-size: 24px; opacity: 0.4;">🏷️</span>';
      sumLogoTitle.textContent = 'No Active Logo';
      sumLogoBadge.textContent = 'Inactive';
      sumLogoBadge.className = 'summary-tag empty';
    }

    // 3. Banners Summary
    var banners = (displayData && displayData.banner_images) ? displayData.banner_images : [];
    if (banners.length > 0) {
      sumBannersThumb.innerHTML = '<img src="' + escapeHtml(banners[0].full_url || banners[0].image_url) + '" alt="First Banner" />';
      sumBannersCount.textContent = banners.length + (banners.length === 1 ? ' Active Banner' : ' Active Banners');
      sumBannersBadge.textContent = 'Carousel Active';
      sumBannersBadge.className = 'summary-tag active';
    } else {
      sumBannersThumb.innerHTML = '<span style="font-size: 24px; opacity: 0.4;">🎠</span>';
      sumBannersCount.textContent = '0 Banners';
      sumBannersBadge.textContent = 'No active banners';
      sumBannersBadge.className = 'summary-tag empty';
    }
  }

  function updateCounts() {
    var landingCount = 0;
    var bannerCount = 0;
    var logoCount = 0;

    for (var i = 0; i < allImages.length; i++) {
      var t = allImages[i].image_type;
      if (t === 'landing') landingCount++;
      else if (t === 'banner') bannerCount++;
      else if (t === 'logo') logoCount++;
    }

    if (countAll) countAll.textContent = allImages.length;
    if (countLanding) countLanding.textContent = landingCount;
    if (countBanner) countBanner.textContent = bannerCount;
    if (countLogo) countLogo.textContent = logoCount;
  }

  // ── Render Image Gallery ──────────────────────────────────
  function renderGallery() {
    var filtered = allImages.filter(function (img) {
      if (currentFilter === 'all') return true;
      return img.image_type === currentFilter;
    });

    if (filtered.length === 0) {
      var filterLabel = currentFilter === 'all' ? 'images' : currentFilter + ' images';
      imageGrid.innerHTML =
        '<div class="empty-state" style="grid-column: 1 / -1;">' +
          '<div class="empty-state-icon">🖼️</div>' +
          '<div class="empty-state-title">No ' + escapeHtml(filterLabel) + ' uploaded yet</div>' +
          '<p style="font-size: 13.5px; color: var(--text-med); margin-top: 6px;">' +
            'Use the upload form above to add your first ' + escapeHtml(currentFilter === 'all' ? 'image' : currentFilter) + '.' +
          '</p>' +
        '</div>';
      return;
    }

    var cardsHtml = filtered.map(function (img) {
      var typeClass = 'type-' + img.image_type;
      var typeLabel =
        img.image_type === 'landing'
          ? 'Landing Image'
          : img.image_type === 'banner'
          ? 'Banner Image'
          : 'Logo';

      var isLogo = (img.image_type === 'logo');
      var isChecked = img.is_active ? 'checked' : '';
      var activeLabel = img.is_active ? 'Active' : 'Inactive';
      var activeClass = img.is_active ? 'active' : '';

      return (
        '<div class="image-card" data-id="' + img.id + '">' +
          '<div class="image-card-thumb' + (isLogo ? ' logo-thumb' : '') + '">' +
            '<span class="image-type-badge ' + typeClass + '">' + typeLabel + '</span>' +
            '<img src="' + escapeHtml(img.full_url || img.image_url) + '" alt="' + escapeHtml(img.title || typeLabel) + '" loading="lazy" />' +
          '</div>' +
          '<div class="image-card-body">' +
            '<div class="image-card-meta">' +
              '<div class="image-card-title" title="' + escapeHtml(img.title || 'Untitled') + '">' +
                escapeHtml(img.title || 'Untitled Asset') +
              '</div>' +
              '<div class="image-card-date">' + formatDate(img.created_at) + '</div>' +
              '<div style="margin-top:6px;">' + Portal.renderLocationBadges(img, 2) + '</div>' +
            '</div>' +
            '<div class="image-card-controls">' +
              '<label class="toggle-wrapper" title="Click to toggle active status">' +
                '<span class="toggle-switch">' +
                  '<input type="checkbox" class="toggle-active-chk" data-id="' + img.id + '" data-type="' + img.image_type + '" ' + isChecked + ' />' +
                  '<span class="slider"></span>' +
                '</span>' +
                '<span class="toggle-label ' + activeClass + '">' + activeLabel + '</span>' +
              '</label>' +
              '<div style="display:flex; gap:6px; align-items:center;">' +
                '<button type="button" class="btn btn-secondary btn-sm edit-img-btn" data-id="' + img.id + '">Edit</button>' +
                '<button type="button" class="btn btn-secondary btn-sm delete-img-btn" data-id="' + img.id + '" style="color: var(--red); border-color: var(--red-border);">' +
                  '<span>🗑</span> Delete' +
                '</button>' +
              '</div>' +
            '</div>' +
          '</div>' +
        '</div>'
      );
    }).join('');

    imageGrid.innerHTML = cardsHtml;

    // Attach Toggle Listeners
    var toggles = imageGrid.querySelectorAll('.toggle-active-chk');
    for (var i = 0; i < toggles.length; i++) {
      toggles[i].addEventListener('change', handleToggleStatus);
    }

    // Attach Edit Listeners
    var editBtns = imageGrid.querySelectorAll('.edit-img-btn');
    for (var m = 0; m < editBtns.length; m++) {
      editBtns[m].addEventListener('click', function (ev) {
        openBannerEditModal(ev.currentTarget.getAttribute('data-id'));
      });
    }

    // Attach Delete Listeners
    var delBtns = imageGrid.querySelectorAll('.delete-img-btn');
    for (var j = 0; j < delBtns.length; j++) {
      delBtns[j].addEventListener('click', handleDeleteImage);
    }
  }

  var uploadLocPicker = Portal.LocationPicker.mount('banner-upload-location-picker', {
    mode: 'multi',
    label: 'Visible in Locations',
  });
  var editLocPicker = null;
  var editingBannerId = null;

  function openBannerEditModal(id) {
    var img = allImages.find(function (x) { return String(x.id) === String(id); });
    if (!img) return;
    editingBannerId = img.id;
    var errEl = document.getElementById('banner-edit-alert');
    if (errEl) { errEl.textContent = ''; errEl.classList.remove('show'); }
    document.getElementById('banner-edit-title').value = img.title || '';
    editLocPicker = Portal.LocationPicker.mount('banner-edit-location-picker', {
      mode: 'multi',
      includeInactive: true,
      selectedIds: img.location_ids || (img.location_id ? [img.location_id] : []),
      label: 'Visible in Locations',
    });
    Portal.openModal('banner-edit-modal');
  }

  var editCloseBtn = document.getElementById('banner-edit-close');
  var editCancelBtn = document.getElementById('banner-edit-cancel');
  var editForm = document.getElementById('banner-edit-form');
  if (editCloseBtn) editCloseBtn.addEventListener('click', function () { Portal.closeModal('banner-edit-modal'); });
  if (editCancelBtn) editCancelBtn.addEventListener('click', function () { Portal.closeModal('banner-edit-modal'); });
  Portal.bindModalDismiss('banner-edit-modal');
  if (editForm) {
    editForm.addEventListener('submit', function (e) {
      e.preventDefault();
      if (!editingBannerId) return;
      var errEl = document.getElementById('banner-edit-alert');
      var locErr = editLocPicker ? editLocPicker.validate() : null;
      if (locErr) {
        if (errEl) { errEl.textContent = locErr; errEl.classList.add('show'); }
        return;
      }
      var saveBtn = document.getElementById('banner-edit-save');
      if (saveBtn) { saveBtn.disabled = true; saveBtn.textContent = 'Saving…'; }
      Portal.Api.put('/api/smart-order/images/' + editingBannerId, {
        title: document.getElementById('banner-edit-title').value.trim() || null,
        location_ids: editLocPicker ? editLocPicker.getSelectedIds() : undefined,
      })
        .then(function () {
          Portal.closeModal('banner-edit-modal');
          toast('Image details updated.', 'success');
          loadAllData();
        })
        .catch(function (err) {
          if (errEl) { errEl.textContent = err.message || 'Failed to update.'; errEl.classList.add('show'); }
        })
        .finally(function () {
          if (saveBtn) { saveBtn.disabled = false; saveBtn.textContent = 'Save Changes'; }
        });
    });
  }

  // ── Toggle Status Handler ─────────────────────────────────
  function handleToggleStatus(e) {
    var id = e.target.getAttribute('data-id');
    var isChecked = e.target.checked;
    var imageType = e.target.getAttribute('data-type');

    Portal.Api.patch('/api/smart-order/images/' + id + '/toggle', { is_active: isChecked })
      .then(function (res) {
        if (imageType === 'landing' && isChecked) {
          toast('Landing Image activated. Previously active landing image was deactivated.', 'success');
        } else if (imageType === 'logo' && isChecked) {
          toast('Logo activated. Previously active logo was deactivated.', 'success');
        } else {
          toast(res.message || 'Image status updated successfully.', 'success');
        }
        loadAllData();
      })
      .catch(function (err) {
        toast(err.message || 'Failed to update image status.', 'error');
        // Revert toggle visually
        e.target.checked = !isChecked;
      });
  }

  // ── Delete Image Handler ──────────────────────────────────
  function handleDeleteImage(e) {
    var btn = e.currentTarget;
    var id = btn.getAttribute('data-id');
    if (!id) return;

    confirmAction({
      title: 'Delete Image Asset',
      message: 'Are you sure you want to delete this image? If active, it will immediately stop appearing on customer devices.',
      confirmLabel: 'Delete Image',
      danger: true,
    }).then(function (confirmed) {
      if (!confirmed) return;

      Portal.Api.del('/api/smart-order/images/' + id)
        .then(function () {
          toast('Image deleted successfully.', 'success');
          loadAllData();
        })
        .catch(function (err) {
          toast(err.message || 'Failed to delete image.', 'error');
        });
    });
  }

  // ── Tabs Navigation ───────────────────────────────────────
  for (var k = 0; k < tabButtons.length; k++) {
    tabButtons[k].addEventListener('click', function (e) {
      for (var m = 0; m < tabButtons.length; m++) {
        tabButtons[m].classList.remove('active');
      }
      e.currentTarget.classList.add('active');
      currentFilter = e.currentTarget.getAttribute('data-filter') || 'all';
      renderGallery();
    });
  }

  // ── Refresh Button ────────────────────────────────────────
  if (refreshBtn) {
    refreshBtn.addEventListener('click', function () {
      loadAllData();
      toast('Images refreshed.');
    });
  }

  // Initial load
  updateGuidanceTip();
  loadAllData();

  window.addEventListener('portal:location-change', function () {
    loadAllData();
    if (uploadLocPicker) {
      uploadLocPicker.setSelectedIds([Portal.Location.resolveForWrite()].filter(Boolean));
    }
  });
})();
