/**
 * Smart Ordering Headline Text & Color Configuration · Admin Panel
 */
(function () {
  'use strict';

  var user = Portal.initPage('smart-ordering-config');
  if (!user) return;

  var toast = Portal.toast;

  // DOM Elements - Inputs & Pickers
  var configForm = document.getElementById('config-form');
  var heading1Input = document.getElementById('heading-1-input');
  var color1Picker = document.getElementById('color-1-picker');
  var color1Hex = document.getElementById('color-1-hex');

  var heading2Input = document.getElementById('heading-2-input');
  var color2Picker = document.getElementById('color-2-picker');
  var color2Hex = document.getElementById('color-2-hex');

  // DOM Elements - Live Preview
  var previewLine1 = document.getElementById('preview-line-1');
  var previewLine2 = document.getElementById('preview-line-2');

  // DOM Elements - Actions
  var saveConfigBtn = document.getElementById('save-config-btn');
  var resetDefaultsBtn = document.getElementById('reset-defaults-btn');
  var swatchChips = document.querySelectorAll('.swatch-chip');

  /**
   * Updates the live customer mobile header preview in real time
   */
  function updateLivePreview() {
    var text1 = heading1Input.value.trim() || 'Good Food,';
    var text2 = heading2Input.value.trim() || 'Great Mood';
    var col1 = color1Hex.value.trim() || '#111827';
    var col2 = color2Hex.value.trim() || '#16a34a';

    if (previewLine1) {
      previewLine1.textContent = text1;
      previewLine1.style.color = col1;
    }

    if (previewLine2) {
      previewLine2.textContent = text2;
      previewLine2.style.color = col2;
    }
  }

  // ── Color Swatch & Hex Synchronization ────────────────────
  function isValidHex(hex) {
    return /^#([A-Fa-f0-9]{3}|[A-Fa-f0-9]{6})$/.test(hex);
  }

  // Heading 1 Color Sync
  color1Picker.addEventListener('input', function () {
    color1Hex.value = color1Picker.value.toUpperCase();
    updateLivePreview();
  });

  color1Hex.addEventListener('input', function () {
    var val = color1Hex.value.trim();
    if (val && val.charAt(0) !== '#') {
      val = '#' + val;
      color1Hex.value = val;
    }
    if (isValidHex(val)) {
      color1Picker.value = val;
      updateLivePreview();
    }
  });

  // Heading 2 Color Sync
  color2Picker.addEventListener('input', function () {
    color2Hex.value = color2Picker.value.toUpperCase();
    updateLivePreview();
  });

  color2Hex.addEventListener('input', function () {
    var val = color2Hex.value.trim();
    if (val && val.charAt(0) !== '#') {
      val = '#' + val;
      color2Hex.value = val;
    }
    if (isValidHex(val)) {
      color2Picker.value = val;
      updateLivePreview();
    }
  });

  // Text Inputs Sync
  heading1Input.addEventListener('input', updateLivePreview);
  heading2Input.addEventListener('input', updateLivePreview);

  // Quick Swatch Palette Click
  for (var i = 0; i < swatchChips.length; i++) {
    swatchChips[i].addEventListener('click', function (e) {
      var target = e.currentTarget.getAttribute('data-target');
      var color = e.currentTarget.getAttribute('data-color');
      if (target === '1') {
        color1Picker.value = color;
        color1Hex.value = color.toUpperCase();
      } else if (target === '2') {
        color2Picker.value = color;
        color2Hex.value = color.toUpperCase();
      }
      updateLivePreview();
    });
  }

  // ── Reset to Defaults ─────────────────────────────────────
  resetDefaultsBtn.addEventListener('click', function () {
    heading1Input.value = 'Good Food,';
    color1Picker.value = '#111827';
    color1Hex.value = '#111827';

    heading2Input.value = 'Great Mood';
    color2Picker.value = '#16a34a';
    color2Hex.value = '#16a34a';

    updateLivePreview();
    toast('Reset to default values. Click "Save Configuration" to persist.');
  });

  // ── Form Save Handler ─────────────────────────────────────
  configForm.addEventListener('submit', function (e) {
    e.preventDefault();

    var heading1 = heading1Input.value.trim() || 'Good Food,';
    var color1 = color1Hex.value.trim() || '#111827';
    var heading2 = heading2Input.value.trim() || 'Great Mood';
    var color2 = color2Hex.value.trim() || '#16a34a';

    if (!isValidHex(color1)) {
      toast('Please enter a valid hex color code for Heading 1 (e.g. #111827)', 'error');
      color1Hex.focus();
      return;
    }

    if (!isValidHex(color2)) {
      toast('Please enter a valid hex color code for Heading 2 (e.g. #16a34a)', 'error');
      color2Hex.focus();
      return;
    }

    var originalBtnText = saveConfigBtn.innerHTML;
    saveConfigBtn.disabled = true;
    saveConfigBtn.innerHTML = '<span>⏳</span> Saving…';

    Portal.Api.post('/api/smart-order/config', {
      heading_1: heading1,
      color_1: color1,
      heading_2: heading2,
      color_2: color2,
    })
      .then(function (res) {
        toast(res.message || 'Smart Ordering headline configuration saved successfully.', 'success');
        if (res.config) {
          applyConfigValues(res.config);
        }
      })
      .catch(function (err) {
        toast(err.message || 'Failed to save configuration. Please try again.', 'error');
      })
      .finally(function () {
        saveConfigBtn.disabled = false;
        saveConfigBtn.innerHTML = originalBtnText;
      });
  });

  // ── Fetch Initial Configuration ───────────────────────────
  function applyConfigValues(cfg) {
    if (!cfg) return;

    if (cfg.heading_1 !== undefined) {
      heading1Input.value = cfg.heading_1;
    }
    if (cfg.color_1) {
      color1Picker.value = cfg.color_1;
      color1Hex.value = cfg.color_1.toUpperCase();
    }

    if (cfg.heading_2 !== undefined) {
      heading2Input.value = cfg.heading_2;
    }
    if (cfg.color_2) {
      color2Picker.value = cfg.color_2;
      color2Hex.value = cfg.color_2.toUpperCase();
    }

    updateLivePreview();
  }

  function loadConfig() {
    Portal.Api.get('/api/smart-order/config')
      .then(function (res) {
        if (res && res.config) {
          applyConfigValues(res.config);
        }
      })
      .catch(function (err) {
        toast('Failed to load configuration: ' + (err.message || 'Network error'), 'error');
      });
  }

  // Initialize
  loadConfig();
})();
