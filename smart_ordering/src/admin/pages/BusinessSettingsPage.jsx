import React, { useEffect, useState } from 'react';
import {
  FiAlertCircle,
  FiAward,
  FiCheck,
  FiCheckCircle,
  FiCreditCard,
  FiDollarSign,
  FiEdit2,
  FiHash,
  FiInfo,
  FiLayers,
  FiLock,
  FiPercent,
  FiPlus,
  FiPower,
  FiRefreshCw,
  FiSave,
  FiSettings,
  FiShoppingBag,
  FiTag,
  FiTrash2,
  FiTrendingUp,
  FiUsers,
  FiX,
  FiZap,
} from 'react-icons/fi';
import { AdminApi, useAdminLocation } from '../adminApi';
import {
  AdminCheckbox,
  AdminModal,
  AdminSelect,
  EditingLocationBanner,
  LocationBadges,
  LocationEditSelectorModal,
  LocationPicker,
  getEffectiveValuesForLocation,
  useAdminFeedback,
} from '../adminUi';
import './BusinessSettingsPage.css';

function fmtPct(v) {
  const n = parseFloat(v);
  if (!Number.isFinite(n)) return '0';
  return String(parseFloat(n.toFixed(4)));
}

function isPermanentCash(m) {
  if (!m) return false;
  return (
    Number(m.is_permanent) === 1 ||
    String(m.code || '').trim().toLowerCase() === 'cash' ||
    String(m.name || '').trim().toLowerCase() === 'cash'
  );
}

function normalizeAvailableIn(val) {
  if (val === 'POS' || val === 'Smart Ordering' || val === 'Both') return val;
  return 'Both';
}

function computeRoundOff(amount, enabled, type, valueStr) {
  const num = parseFloat(amount);
  if (!Number.isFinite(num) || num <= 0) {
    return { original: 0, adjustment: 0, payable: 0 };
  }
  if (!enabled) {
    const orig2 = Math.round(num * 100) / 100;
    return { original: orig2, adjustment: 0, payable: orig2 };
  }
  let step = parseFloat(valueStr);
  if (!Number.isFinite(step) || step <= 0) step = 0.05;
  const amountCents = Math.round(num * 100);
  const stepCents = Math.round(step * 100);
  const roundedCents =
    String(type).toLowerCase().includes('down')
      ? Math.floor(amountCents / stepCents) * stepCents
      : Math.ceil(amountCents / stepCents) * stepCents;
  const adjustmentCents = roundedCents - amountCents;
  return {
    original: amountCents / 100,
    adjustment: adjustmentCents / 100,
    payable: roundedCents / 100,
  };
}

const ROUNDOFF_OPTIONS = [
  { type: 'Round Up', value: '0.05', desc: 'Nearest +$0.05 nickel' },
  { type: 'Round Up', value: '0.10', desc: 'Nearest +$0.10 dime' },
  { type: 'Round Up', value: '1.00', desc: 'Nearest whole +$1.00' },
  { type: 'Round Down', value: '0.05', desc: 'Nearest -$0.05 nickel' },
  { type: 'Round Down', value: '0.10', desc: 'Nearest -$0.10 dime' },
  { type: 'Round Down', value: '1.00', desc: 'Nearest whole -$1.00' },
];

export default function BusinessSettingsPage({ businessId, onNavigate }) {
  const { toast, confirm } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [activeTab, setActiveTab] = useState(() => {
    try {
      const p = new URLSearchParams(window.location.search).get('tab');
      if (p === 'tax' || p === 'payments' || p === 'roundoff' || p === 'points' || p === 'commission') return p;
    } catch {
      // ignore
    }
    return 'tax';
  });

  // Tax state
  const [taxesList, setTaxesList] = useState([]);
  const [taxGroupsList, setTaxGroupsList] = useState([]);
  const [activeTaxGroupId, setActiveTaxGroupId] = useState(null);
  const [fallbackTax, setFallbackTax] = useState('5.00');
  const [savingTaxCfg, setSavingTaxCfg] = useState(false);

  // Tax item modal
  const [taxModalOpen, setTaxModalOpen] = useState(false);
  const [taxForm, setTaxForm] = useState({ id: null, name: '', percentage: '', status: 'Active' });
  const [taxFormErr, setTaxFormErr] = useState('');
  const [savingTaxItem, setSavingTaxItem] = useState(false);

  // Tax group modal
  const [groupModalOpen, setGroupModalOpen] = useState(false);
  const [editingGroupLoc, setEditingGroupLoc] = useState(null);
  const [groupUpdateMaster, setGroupUpdateMaster] = useState(false);
  const [groupLocTarget, setGroupLocTarget] = useState(null);
  const [groupForm, setGroupForm] = useState({
    id: null,
    name: '',
    description: '',
    status: 'Active',
    is_default: false,
    tax_ids: [],
    location_ids: [],
  });
  const [groupFormErr, setGroupFormErr] = useState('');
  const [savingGroup, setSavingGroup] = useState(false);

  // Payments state
  const [paymentMethods, setPaymentMethods] = useState([]);
  const [paymentsLoading, setPaymentsLoading] = useState(false);
  const [paymentModalOpen, setPaymentModalOpen] = useState(false);
  const [editingPayLoc, setEditingPayLoc] = useState(null);
  const [payUpdateMaster, setPayUpdateMaster] = useState(false);
  const [payLocTarget, setPayLocTarget] = useState(null);
  const [paymentForm, setPaymentForm] = useState({
    id: null,
    name: '',
    code: '',
    available_in: 'Both',
    display_order: 1,
    is_enabled: true,
    permanent: false,
    location_ids: [],
  });
  const [paymentFormErr, setPaymentFormErr] = useState('');
  const [savingPayment, setSavingPayment] = useState(false);

  // Round-Off state
  const [roundoffEnabled, setRoundoffEnabled] = useState(true);
  const [roundoffType, setRoundoffType] = useState('Round Up');
  const [roundoffValue, setRoundoffValue] = useState('0.05');
  const [previewTestAmount, setPreviewTestAmount] = useState('10.23');
  const [savingRoundoff, setSavingRoundoff] = useState(false);

  // Customer Points state
  const [pointsValue, setPointsValue] = useState('100');
  const [pointsMinOrder, setPointsMinOrder] = useState('10.00');
  const [pointsRedeemAmount, setPointsRedeemAmount] = useState('1.00');
  const [pointsFormErr, setPointsFormErr] = useState('');
  const [savingPoints, setSavingPoints] = useState(false);

  // Commission Configuration state (Master toggle + Business Sales Commission)
  const [commModuleEnabled, setCommModuleEnabled] = useState(true);
  const [commEnabled, setCommEnabled] = useState(false);
  const [commType, setCommType] = useState('None');
  const [commMinOrder, setCommMinOrder] = useState('0');
  const [commFixedAmt, setCommFixedAmt] = useState('0');
  const [commPct, setCommPct] = useState('0');
  const [commStatus, setCommStatus] = useState('Active');
  const [commFormErr, setCommFormErr] = useState('');
  const [savingComm, setSavingComm] = useState(false);

  const bizQuery = businessId ? `?business_id=${encodeURIComponent(businessId)}` : '';

  const applyPointsConfig = (settingsObj, fullData) => {
    const src = settingsObj || {};
    const root = fullData || {};
    const rawPtsVal =
      src.points_value !== undefined
        ? src.points_value
        : root.points_value !== undefined
          ? root.points_value
          : '100';
    const rawMinAmt =
      src.points_min_order_amount !== undefined
        ? src.points_min_order_amount
        : root.points_min_order_amount !== undefined
          ? root.points_min_order_amount
          : '10.00';
    const rawRedeemAmt =
      src.points_redeem_amount !== undefined
        ? src.points_redeem_amount
        : root.points_redeem_amount !== undefined
          ? root.points_redeem_amount
          : '1.00';

    const parsedPts = parseInt(rawPtsVal, 10);
    setPointsValue(String(Number.isFinite(parsedPts) && parsedPts >= 0 ? parsedPts : 100));

    const parsedMin = parseFloat(rawMinAmt);
    setPointsMinOrder((Number.isFinite(parsedMin) && parsedMin >= 0 ? parsedMin : 10).toFixed(2));

    const parsedRedeem = parseFloat(rawRedeemAmt);
    setPointsRedeemAmount((Number.isFinite(parsedRedeem) && parsedRedeem > 0 ? parsedRedeem : 1).toFixed(2));
  };

  const applyTaxValue = (data) => {
    let raw = null;
    if (data !== null && data !== undefined) {
      if (typeof data === 'number' || typeof data === 'string') {
        raw = data;
      } else if (data.tax_percentage !== undefined) {
        raw = data.tax_percentage;
      } else if (data.settings && data.settings.tax_percentage !== undefined) {
        raw = data.settings.tax_percentage;
      }
    }
    if (raw === null || raw === undefined) raw = '5.00';
    const parsed = parseFloat(raw);
    setFallbackTax(Number.isFinite(parsed) ? parsed.toFixed(2) : '5.00');
    if (data && typeof data === 'object' && data.active_tax_group_id !== undefined) {
      setActiveTaxGroupId(data.active_tax_group_id ? Number(data.active_tax_group_id) : null);
    }
  };

  const fetchMultiTaxData = async () => {
    try {
      const data = await AdminApi.get(`/api/taxes${bizQuery}`);
      if (data && data.success) {
        setTaxesList(Array.isArray(data.taxes) ? data.taxes : []);
        setTaxGroupsList(Array.isArray(data.tax_groups) ? data.tax_groups : []);
        setActiveTaxGroupId(data.active_tax_group_id ? Number(data.active_tax_group_id) : null);
      }
    } catch (err) {
      toast(err.message || 'Failed to load taxes.', 'error');
    }
  };

  const loadPaymentMethods = async () => {
    setPaymentsLoading(true);
    try {
      const data = await AdminApi.get(`/api/payment-methods${bizQuery}`);
      if (data.success && Array.isArray(data.payment_methods)) {
        setPaymentMethods(data.payment_methods);
      }
    } catch (err) {
      toast(err.message || 'Failed to load payment types.', 'error');
    } finally {
      setPaymentsLoading(false);
    }
  };

  const fetchCommissionConfig = async () => {
    try {
      const res = await AdminApi.get(`/api/sales-commission/config${bizQuery}`);
      const c = res?.config || {};
      const modEnabled = c.module_enabled !== false;
      setCommModuleEnabled(modEnabled);
      setCommEnabled(modEnabled && Boolean(c.is_commission_enabled ?? c.sales_commission_enabled));
      setCommType(c.commission_type || 'None');
      setCommMinOrder(String(c.minimum_order_amount ?? 0));
      setCommFixedAmt(String(c.fixed_commission_amount ?? 0));
      setCommPct(String(c.commission_percentage ?? 0));
      setCommStatus(c.status || 'Active');
    } catch {
      // ignore if schema not initialized yet
    }
  };

  const loadAllSettings = async () => {
    try {
      const data = await AdminApi.get(`/api/settings${bizQuery}`);
      if (data.success && data.settings) {
        applyTaxValue(data.settings);
        const s = data.settings;
        const enabled =
          s.round_off_enabled === undefined
            ? true
            : s.round_off_enabled === 'true' || s.round_off_enabled === '1' || s.round_off_enabled === true;
        setRoundoffEnabled(enabled);
        setRoundoffType(s.round_off_type || 'Round Up');
        setRoundoffValue(s.round_off_value || '0.05');
        applyPointsConfig(data.settings, data);
      }
    } catch {
      try {
        const taxRes = await AdminApi.get(`/api/settings/tax${bizQuery}`);
        if (taxRes?.success) applyTaxValue(taxRes);
      } catch {
        // ignore
      }
    }
    fetchMultiTaxData();
    loadPaymentMethods();
    fetchCommissionConfig();
  };

  useEffect(() => {
    loadAllSettings();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  const handleSwitchTab = (key) => {
    setActiveTab(key);
    try {
      const url = new URL(window.location.href);
      url.searchParams.set('tab', key);
      if (businessId && !url.searchParams.get('business_id')) {
        url.searchParams.set('business_id', String(businessId));
      }
      window.history.replaceState({}, '', url.toString());
    } catch {
      // ignore
    }
  };

  // Save Fallback Tax + Active Tax Group
  const handleSaveTaxConfig = async (e) => {
    e.preventDefault();
    const val = parseFloat(fallbackTax);
    if (Number.isNaN(val) || val < 0 || val > 100) {
      toast('Please enter a valid tax percentage between 0 and 100.', 'error');
      return;
    }
    setSavingTaxCfg(true);
    try {
      const [taxRes, groupRes] = await Promise.all([
        AdminApi.post(`/api/settings${bizQuery}`, {
          business_id: businessId,
          setting_key: 'tax_percentage',
          setting_value: val.toFixed(2),
        }),
        AdminApi.post(`/api/settings${bizQuery}`, {
          business_id: businessId,
          setting_key: 'active_tax_group_id',
          setting_value: activeTaxGroupId !== null ? String(activeTaxGroupId) : '',
        }),
      ]);
      if (taxRes?.value !== undefined) applyTaxValue(taxRes.value);
      setActiveTaxGroupId(groupRes?.active_tax_group_id ? Number(groupRes.active_tax_group_id) : null);
      toast('Tax configuration saved successfully.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to save tax configuration.', 'error');
    } finally {
      setSavingTaxCfg(false);
    }
  };

  // Individual Tax CRUD
  const openTaxModal = (taxObj = null) => {
    setTaxFormErr('');
    if (taxObj) {
      setTaxForm({
        id: taxObj.id,
        name: taxObj.name || '',
        percentage: fmtPct(taxObj.percentage),
        status: taxObj.status || 'Active',
      });
    } else {
      setTaxForm({ id: null, name: '', percentage: '', status: 'Active' });
    }
    setTaxModalOpen(true);
  };

  const handleSaveTaxItem = async (e) => {
    e?.preventDefault();
    setTaxFormErr('');
    const name = taxForm.name.trim();
    const pct = parseFloat(taxForm.percentage);
    if (!name) return setTaxFormErr('Tax name is required.');
    if (Number.isNaN(pct) || pct < 0 || pct > 100) {
      return setTaxFormErr('Percentage must be a valid number between 0 and 100.');
    }

    setSavingTaxItem(true);
    try {
      const payload = {
        business_id: businessId,
        name,
        percentage: pct,
        status: taxForm.status || 'Active',
      };
      const data = taxForm.id
        ? await AdminApi.put(`/api/taxes/${taxForm.id}${bizQuery}`, payload)
        : await AdminApi.post(`/api/taxes${bizQuery}`, payload);
      if (Array.isArray(data.taxes)) setTaxesList(data.taxes);
      if (Array.isArray(data.tax_groups)) setTaxGroupsList(data.tax_groups);
      setTaxModalOpen(false);
      toast(taxForm.id ? 'Tax updated successfully.' : 'Tax added successfully.', 'success');
    } catch (err) {
      setTaxFormErr(err.message || 'Failed to save tax.');
    } finally {
      setSavingTaxItem(false);
    }
  };

  const handleDeleteTax = async (taxObj) => {
    const ok = await confirm({
      title: 'Delete Tax?',
      itemName: `${taxObj.name} (${fmtPct(taxObj.percentage)}%)`,
      message: 'Remove this tax rate? It will also be unlinked from any Tax Groups using it (past orders keep their snapshots).',
      confirmLabel: 'Delete Tax',
      danger: true,
    });
    if (!ok) return;
    try {
      const data = await AdminApi.del(`/api/taxes/${taxObj.id}${bizQuery}`);
      if (Array.isArray(data.taxes)) setTaxesList(data.taxes);
      if (Array.isArray(data.tax_groups)) setTaxGroupsList(data.tax_groups);
      if (data.active_tax_group_id !== undefined) {
        setActiveTaxGroupId(data.active_tax_group_id ? Number(data.active_tax_group_id) : null);
      }
      toast('Tax deleted.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to delete tax.', 'error');
    }
  };

  // Tax Group CRUD
  const openTaxGroupFormForLocation = (groupObj = null, locationObj = null) => {
    setGroupFormErr('');
    setEditingGroupLoc(locationObj || null);
    setGroupUpdateMaster(false);
    if (groupObj) {
      const eff = locationObj ? getEffectiveValuesForLocation(groupObj, locationObj.id) : groupObj;
      const ids = groupObj.tax_ids || (groupObj.taxes || []).map((tx) => tx.id);
      const isDef =
        Boolean(eff.is_default) ||
        (locationObj &&
          Number(locationObj.id) === Number(writeLocationId) &&
          activeTaxGroupId &&
          Number(activeTaxGroupId) === Number(groupObj.id));
      setGroupForm({
        id: groupObj.id,
        name: eff.name || groupObj.name || '',
        description: eff.description ?? groupObj.description ?? '',
        status: eff.status || 'Active',
        is_default: Boolean(isDef),
        tax_ids: ids.map((x) => Number(x)),
        location_ids: Array.isArray(groupObj.location_ids)
          ? groupObj.location_ids
          : groupObj.location_id
            ? [groupObj.location_id]
            : writeLocationId
              ? [writeLocationId]
              : [],
      });
    } else {
      setGroupForm({
        id: null,
        name: '',
        description: '',
        status: 'Active',
        is_default: false,
        tax_ids: [],
        location_ids: writeLocationId ? [writeLocationId] : [],
      });
    }
    setGroupModalOpen(true);
  };

  const openTaxGroupModal = (groupObj = null) => {
    if (!groupObj) {
      openTaxGroupFormForLocation(null, null);
      return;
    }
    setGroupLocTarget(groupObj);
  };

  const toggleGroupTaxId = (id) => {
    const numId = Number(id);
    setGroupForm((prev) => {
      const exists = prev.tax_ids.includes(numId);
      return {
        ...prev,
        tax_ids: exists ? prev.tax_ids.filter((x) => x !== numId) : [...prev.tax_ids, numId],
      };
    });
  };

  const groupTotalPct = groupForm.tax_ids.reduce((acc, tid) => {
    const found = taxesList.find((t) => Number(t.id) === Number(tid));
    return acc + (found ? Number(found.percentage || 0) : 0);
  }, 0);

  const handleSaveTaxGroup = async (e) => {
    e?.preventDefault();
    setGroupFormErr('');
    const isMasterAllowed = !editingGroupLoc || groupUpdateMaster;
    const name = groupForm.name.trim();
    if (isMasterAllowed && !name) return setGroupFormErr('Tax group name is required.');
    if (isMasterAllowed && !groupForm.tax_ids.length) {
      return setGroupFormErr('Please select at least one tax for this group.');
    }
    if (!editingGroupLoc && (!Array.isArray(groupForm.location_ids) || groupForm.location_ids.length === 0)) {
      return setGroupFormErr('Select at least one business location.');
    }

    setSavingGroup(true);
    try {
      let payload;
      let reqOpts;
      if (groupForm.id && editingGroupLoc) {
        payload = {
          business_id: businessId,
          edit_scope: 'location',
          location_id: editingGroupLoc.id,
          status: groupForm.status || 'Active',
          is_default: Boolean(groupForm.is_default),
        };
        if (isMasterAllowed) {
          payload.update_master = true;
          payload.name = name;
          payload.description = groupForm.description.trim() || null;
          payload.tax_ids = groupForm.tax_ids;
        }
        reqOpts = { locationId: editingGroupLoc.id };
      } else {
        payload = {
          business_id: businessId,
          name,
          description: groupForm.description.trim() || null,
          tax_ids: groupForm.tax_ids,
          status: groupForm.status || 'Active',
          location_ids: groupForm.location_ids,
        };
      }
      const data = groupForm.id
        ? await AdminApi.put(`/api/taxes/groups/${groupForm.id}${bizQuery}`, payload, reqOpts)
        : await AdminApi.post(`/api/taxes/groups${bizQuery}`, payload);
      if (Array.isArray(data.tax_groups)) setTaxGroupsList(data.tax_groups);
      if (data.active_tax_group_id !== undefined) {
        setActiveTaxGroupId(data.active_tax_group_id ? Number(data.active_tax_group_id) : null);
      }
      setGroupModalOpen(false);
      setEditingGroupLoc(null);
      toast(groupForm.id ? 'Tax group updated successfully.' : 'Tax group created successfully.', 'success');
    } catch (err) {
      setGroupFormErr(err.message || 'Failed to save tax group.');
    } finally {
      setSavingGroup(false);
    }
  };

  const handleActivateTaxGroup = async (id) => {
    try {
      const data = await AdminApi.put(
        `/api/taxes/active-group${bizQuery}`,
        {
          business_id: businessId,
          ...(writeLocationId ? { location_id: writeLocationId } : {}),
          tax_group_id: id,
        },
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      setActiveTaxGroupId(data.active_tax_group_id ? Number(data.active_tax_group_id) : null);
      if (Array.isArray(data.tax_groups)) setTaxGroupsList(data.tax_groups);
      toast(data.message || 'Active Tax Group updated.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to activate tax group.', 'error');
    }
  };

  const handleDeleteTaxGroup = async (groupObj) => {
    const ok = await confirm({
      title: 'Delete Tax Group?',
      itemName: `${groupObj.name} (${fmtPct(groupObj.total_percentage)}%)`,
      message: 'Remove this tax group? If currently active for carts, checkout will revert to the default fallback rate.',
      confirmLabel: 'Delete Group',
      danger: true,
    });
    if (!ok) return;
    try {
      const data = await AdminApi.del(`/api/taxes/groups/${groupObj.id}${bizQuery}`);
      if (Array.isArray(data.tax_groups)) setTaxGroupsList(data.tax_groups);
      if (data.active_tax_group_id !== undefined) {
        setActiveTaxGroupId(data.active_tax_group_id ? Number(data.active_tax_group_id) : null);
      }
      toast('Tax group deleted.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to delete tax group.', 'error');
    }
  };

  // Payment Methods CRUD
  const openPaymentFormForLocation = (m = null, locationObj = null) => {
    setPaymentFormErr('');
    setEditingPayLoc(locationObj || null);
    setPayUpdateMaster(false);
    if (m) {
      const eff = locationObj ? getEffectiveValuesForLocation(m, locationObj.id) : m;
      setPaymentForm({
        id: m.id,
        name: eff.name || m.name || '',
        code: eff.code || m.code || '',
        available_in: normalizeAvailableIn(eff.available_in),
        display_order: eff.display_order !== undefined && eff.display_order !== null ? eff.display_order : 1,
        is_enabled: Number(eff.is_enabled) === 1 || eff.is_enabled === true,
        permanent: isPermanentCash(m),
        location_ids: Array.isArray(m.location_ids)
          ? m.location_ids
          : m.location_id
            ? [m.location_id]
            : writeLocationId
              ? [writeLocationId]
              : [],
      });
    } else {
      const maxOrder = paymentMethods.reduce((mx, x) => Math.max(mx, Number(x.display_order) || 0), 0);
      setPaymentForm({
        id: null,
        name: '',
        code: '',
        available_in: 'Both',
        display_order: maxOrder + 1,
        is_enabled: true,
        permanent: false,
        location_ids: writeLocationId ? [writeLocationId] : [],
      });
    }
    setPaymentModalOpen(true);
  };

  const openPaymentModal = (m = null) => {
    if (!m) {
      openPaymentFormForLocation(null, null);
      return;
    }
    setPayLocTarget(m);
  };

  const handleSavePayment = async (e) => {
    e?.preventDefault();
    setPaymentFormErr('');
    const isMasterAllowed = !editingPayLoc || payUpdateMaster;
    const name = paymentForm.name.trim();
    const code = paymentForm.code.trim().toLowerCase();
    if (isMasterAllowed && !name) return setPaymentFormErr('Payment type name is required.');
    if (isMasterAllowed && !code) return setPaymentFormErr('Identifier code is required.');
    if (!paymentForm.id && (!Array.isArray(paymentForm.location_ids) || paymentForm.location_ids.length === 0)) {
      return setPaymentFormErr('Select at least one business location.');
    }

    setSavingPayment(true);
    try {
      let payload;
      let reqOpts;
      if (paymentForm.id && editingPayLoc) {
        payload = {
          business_id: businessId,
          edit_scope: 'location',
          location_id: editingPayLoc.id,
          display_order: Number.isNaN(Number(paymentForm.display_order)) ? 1 : Number(paymentForm.display_order),
          is_enabled: paymentForm.is_enabled,
          available_in: paymentForm.available_in,
        };
        if (isMasterAllowed) {
          payload.update_master = true;
          payload.name = name;
          payload.code = code;
        }
        reqOpts = { locationId: editingPayLoc.id };
      } else {
        payload = {
          business_id: businessId,
          name,
          code,
          display_order: Number.isNaN(Number(paymentForm.display_order)) ? 1 : Number(paymentForm.display_order),
          is_enabled: paymentForm.is_enabled,
          available_in: paymentForm.available_in,
          location_ids: paymentForm.location_ids,
        };
      }
      if (paymentForm.id) {
        await AdminApi.put(`/api/payment-methods/${paymentForm.id}${bizQuery}`, payload, reqOpts);
      } else {
        await AdminApi.post(`/api/payment-methods${bizQuery}`, payload);
      }
      setPaymentModalOpen(false);
      setEditingPayLoc(null);
      toast(paymentForm.id ? 'Payment type updated.' : 'Payment type added.', 'success');
      loadPaymentMethods();
    } catch (err) {
      setPaymentFormErr(err.message || 'Could not save payment type.');
    } finally {
      setSavingPayment(false);
    }
  };

  const getPayLocOpts = (m) => {
    const lid = m?.location_id || (Array.isArray(m?.location_ids) && m.location_ids[0]);
    return lid ? { locationId: lid } : undefined;
  };

  const handleTogglePayment = async (m, enable) => {
    try {
      const data = await AdminApi.put(
        `/api/payment-methods/${m.id}/toggle${bizQuery}`,
        {
          business_id: businessId,
          is_enabled: enable,
        },
        getPayLocOpts(m)
      );
      toast(data.message || 'Payment status updated.', 'success');
      loadPaymentMethods();
    } catch (err) {
      toast(err.message || 'Failed to update status.', 'error');
      loadPaymentMethods();
    }
  };

  const handleDeletePayment = async (m) => {
    if (isPermanentCash(m)) {
      toast('Cash is a permanent payment type and cannot be deleted.', 'error');
      return;
    }
    const ok = await confirm({
      title: 'Delete Payment Type?',
      itemName: `${m.name} (${m.code})`,
      message: 'Orders that used this payment type will keep their record, but it will no longer be available for new transactions.',
      confirmLabel: 'Delete Payment',
      danger: true,
    });
    if (!ok) return;
    try {
      await AdminApi.del(`/api/payment-methods/${m.id}${bizQuery}`, getPayLocOpts(m));
      toast('Payment type deleted.', 'success');
      loadPaymentMethods();
    } catch (err) {
      toast(err.message || 'Failed to delete payment type.', 'error');
    }
  };

  // Save Round-Off
  const handleSaveRoundoff = async () => {
    setSavingRoundoff(true);
    try {
      await AdminApi.post(`/api/settings${bizQuery}`, {
        business_id: businessId,
        settings: {
          round_off_enabled: roundoffEnabled ? 'true' : 'false',
          round_off_type: roundoffType,
          round_off_value: roundoffValue,
        },
      });
      toast('Round-off configuration saved successfully.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to save round-off configuration.', 'error');
    } finally {
      setSavingRoundoff(false);
    }
  };

  // Save Customer Points Settings
  const handleSavePoints = async (e) => {
    e?.preventDefault();
    setPointsFormErr('');
    const ptsRaw = String(pointsValue ?? '').trim();
    const minRaw = String(pointsMinOrder ?? '').trim();
    const redeemRaw = String(pointsRedeemAmount ?? '').trim();

    const ptsVal = Number(ptsRaw);
    const minAmt = Number(minRaw);
    const redeemAmt = Number(redeemRaw);

    if (ptsRaw === '' || !Number.isFinite(ptsVal) || Math.floor(ptsVal) !== ptsVal || ptsVal < 0) {
      setPointsFormErr('Points Value must be a non-negative whole number (e.g. 100).');
      return;
    }
    if (minRaw === '' || !Number.isFinite(minAmt) || minAmt < 0) {
      setPointsFormErr('Minimum Order Amount must be 0 or greater (e.g. 10).');
      return;
    }
    if (redeemRaw === '' || !Number.isFinite(redeemAmt) || redeemAmt <= 0) {
      setPointsFormErr('Points Redemption Amount must be greater than 0 (e.g. 1, 1.25, 0.50).');
      return;
    }

    setSavingPoints(true);
    try {
      const data = await AdminApi.post(`/api/settings${bizQuery}`, {
        business_id: businessId,
        settings: {
          points_value: String(ptsVal),
          points_min_order_amount: minAmt.toFixed(2),
          points_redeem_amount: redeemAmt.toFixed(2),
        },
      });
      if (data?.success) {
        applyPointsConfig(data.settings, data);
        toast('Customer Points settings saved successfully.', 'success');
      } else {
        setPointsFormErr(data?.message || 'Failed to save Customer Points settings.');
      }
    } catch (err) {
      setPointsFormErr(err.message || 'Failed to save Customer Points settings.');
    } finally {
      setSavingPoints(false);
    }
  };

  // Save Business Commission Toggle & Business Sales Commission Configuration
  const handleSaveCommission = async (e) => {
    e?.preventDefault();
    setCommFormErr('');

    if (!commModuleEnabled) {
      return setCommFormErr(
        'Sales Commission Module is turned OFF in Super Admin / Business Details. Enable it first to activate Business Sales Commission.'
      );
    }

    if (!commEnabled) {
      setSavingComm(true);
      try {
        await AdminApi.put(
          `/api/sales-commission/config${bizQuery}`,
          {
            business_id: businessId,
            ...(writeLocationId ? { location_id: writeLocationId } : {}),
            is_commission_enabled: false,
          },
          writeLocationId ? { locationId: writeLocationId } : undefined
        );
        toast('Business sales commission turned OFF.', 'success');
        await fetchCommissionConfig();
      } catch (err) {
        setCommFormErr(err.message || 'Failed to save Commission Configuration.');
      } finally {
        setSavingComm(false);
      }
      return;
    }

    const minVal = parseFloat(commMinOrder || '0');
    const fixedVal = parseFloat(commFixedAmt || '0');
    const pctVal = parseFloat(commPct || '0');
    if (!Number.isFinite(minVal) || minVal < 0) {
      return setCommFormErr('Minimum Order Amount must be 0 or greater.');
    }
    if (commType === 'Fixed' && (!Number.isFinite(fixedVal) || fixedVal < 0)) {
      return setCommFormErr('Fixed Commission Amount must be 0 or greater.');
    }
    if (commType === 'Percentage' && (!Number.isFinite(pctVal) || pctVal < 0 || pctVal > 100)) {
      return setCommFormErr('Commission Percentage must be between 0 and 100.');
    }

    setSavingComm(true);
    try {
      await AdminApi.put(
        `/api/sales-commission/config${bizQuery}`,
        {
          business_id: businessId,
          ...(writeLocationId ? { location_id: writeLocationId } : {}),
          is_commission_enabled: true,
          commission_type: commType,
          minimum_order_amount: minVal,
          fixed_commission_amount: commType === 'Fixed' ? fixedVal : 0,
          commission_percentage: commType === 'Percentage' ? pctVal : 0,
          status: commStatus,
        },
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      toast('Commission configuration saved successfully.', 'success');
      await fetchCommissionConfig();
    } catch (err) {
      setCommFormErr(err.message || 'Failed to save Commission Configuration.');
    } finally {
      setSavingComm(false);
    }
  };

  const enabledPayments = paymentMethods.filter((m) => Number(m.is_enabled) === 1);
  const posEnabledCount = enabledPayments.filter((m) => {
    const ch = normalizeAvailableIn(m.available_in);
    return ch === 'POS' || ch === 'Both';
  }).length;
  const smartEnabledCount = enabledPayments.filter((m) => {
    const ch = normalizeAvailableIn(m.available_in);
    return ch === 'Smart Ordering' || ch === 'Both';
  }).length;
  const disabledPaymentsCount = paymentMethods.length - enabledPayments.length;

  const roPreview = computeRoundOff(previewTestAmount, roundoffEnabled, roundoffType, roundoffValue);
  const parsedPtsVal = parseInt(pointsValue, 10);
  const validPtsValue = Number.isFinite(parsedPtsVal) && parsedPtsVal >= 0 ? parsedPtsVal : 100;
  const parsedMinAmt = parseFloat(pointsMinOrder);
  const validMinOrder = Number.isFinite(parsedMinAmt) && parsedMinAmt >= 0 ? parsedMinAmt : 10;
  const parsedRedeemRate = parseFloat(pointsRedeemAmount);
  const validRedeemRate = Number.isFinite(parsedRedeemRate) && parsedRedeemRate > 0 ? parsedRedeemRate : 1;
  const redeemRateFormulaText = validRedeemRate % 1 === 0 ? validRedeemRate.toFixed(0) : validRedeemRate.toFixed(2);

  const taxToneClasses = ['bs-tax-purple', 'bs-tax-blue', 'bs-tax-orange'];

  return (
    <div className="bs-page">
      <header className="bs-header" style={{ justifyContent: 'space-between', flexWrap: 'wrap' }}>
        <div className="bs-header-left">
          <div className="bs-header-icon">
            <FiSettings />
          </div>
          <div>
            <h1>Business Settings</h1>
            <p>Configure tax, payment methods, round-off, and customer points rules for your business.</p>
          </div>
        </div>
        {onNavigate ? (
          <button
            type="button"
            className="adm-btn adm-btn-secondary"
            onClick={() => onNavigate('customer-settings')}
          >
            <FiUsers />
            <span>Customer Settings</span>
          </button>
        ) : null}
      </header>

      <nav className="bs-tabs">
        <button
          type="button"
          className={`bs-tab ${activeTab === 'tax' ? 'active' : ''}`}
          onClick={() => handleSwitchTab('tax')}
        >
          <FiPercent />
          <span>Tax Configuration</span>
        </button>
        <button
          type="button"
          className={`bs-tab ${activeTab === 'payments' ? 'active' : ''}`}
          onClick={() => handleSwitchTab('payments')}
        >
          <FiCreditCard />
          <span>Payment Configuration</span>
        </button>
        <button
          type="button"
          className={`bs-tab ${activeTab === 'roundoff' ? 'active' : ''}`}
          onClick={() => handleSwitchTab('roundoff')}
        >
          <FiPower />
          <span>Round-Off Configuration</span>
        </button>
        <button
          type="button"
          className={`bs-tab ${activeTab === 'points' ? 'active' : ''}`}
          onClick={() => handleSwitchTab('points')}
        >
          <FiAward />
          <span>Customer Points</span>
        </button>
        <button
          type="button"
          className={`bs-tab ${activeTab === 'commission' ? 'active' : ''}`}
          onClick={() => handleSwitchTab('commission')}
        >
          <FiPercent />
          <span>Commission Configuration</span>
        </button>
      </nav>

      {/* TAB 1: TAX CONFIGURATION */}
      {activeTab === 'tax' && (
        <main className="bs-grid">
          {/* GST & Fallback Config */}
          <section className="bs-card bs-gst-card">
            <div className="bs-card-header">
              <div className="bs-card-title">
                <div className="bs-section-icon">
                  <FiRefreshCw />
                </div>
                <div>
                  <h2>Activate GST Tax &amp; Fallback Rate</h2>
                  <p>Control whether multi-component GST Tax Groups or a single fallback rate applies to bills.</p>
                </div>
              </div>
              <span className={`adm-badge ${activeTaxGroupId ? 'adm-badge-green' : 'adm-badge-amber'}`}>
                <span className="adm-status-dot" />
                {activeTaxGroupId ? 'Tax Group Active' : 'Fallback Rate Active'}
              </span>
            </div>

            <form className="bs-gst-content" onSubmit={handleSaveTaxConfig}>
              {(() => {
                const selectedGroup = taxGroupsList.find((g) => Number(g.id) === Number(activeTaxGroupId)) || null;
                return (
                  <>
                    <div className={`bs-gst-status-banner ${selectedGroup ? 'group-mode' : 'fallback-mode'}`}>
                      <div className="bs-gst-status-icon">
                        {selectedGroup ? <FiLayers /> : <FiPercent />}
                      </div>
                      <div style={{ flex: 1, minWidth: 200 }}>
                        <div className="bs-gst-status-heading">
                          {selectedGroup
                            ? `Active Tax Rule: ${selectedGroup.name} (${fmtPct(selectedGroup.total_percentage)}%)`
                            : `Fallback Tax Rule Active: ${fmtPct(fallbackTax || 0)}% Single Rate`}
                        </div>
                        <div className="bs-gst-status-sub">
                          {selectedGroup
                            ? 'All POS & Smart Ordering carts automatically split taxes using this group unless overridden per product.'
                            : 'No Tax Group is currently selected. Checkout will apply the single fallback percentage below.'}
                        </div>
                      </div>
                      {selectedGroup?.taxes?.length ? (
                        <div className="bs-tax-tags">
                          {selectedGroup.taxes.map((tx) => (
                            <span key={tx.id} className="bs-tax-tag">
                              {tx.name} {fmtPct(tx.percentage)}%
                            </span>
                          ))}
                        </div>
                      ) : null}
                    </div>

                    <div className="bs-gst-mode-grid">
                      <div className={`bs-gst-mode-panel ${activeTaxGroupId ? 'selected' : ''}`}>
                        <div className="bs-gst-panel-top">
                          <span className="bs-gst-panel-title">
                            <FiLayers /> 1. Tax Group Activation
                          </span>
                          <span className={`adm-badge ${activeTaxGroupId ? 'adm-badge-green' : 'adm-badge-gray'}`}>
                            <span className="adm-status-dot" />
                            {activeTaxGroupId ? 'Primary Active' : 'Not Selected'}
                          </span>
                        </div>
                        <div className="adm-field" style={{ marginBottom: 8 }}>
                          <label className="adm-label" htmlFor="bs-active-tg">
                            Active Tax Group for All Products
                          </label>
                          <select
                            id="bs-active-tg"
                            className="adm-select"
                            value={activeTaxGroupId ? String(activeTaxGroupId) : ''}
                            onChange={(e) => setActiveTaxGroupId(e.target.value ? Number(e.target.value) : null)}
                          >
                            <option value="">-- Use Default Single Tax Rate (No Group) --</option>
                            {taxGroupsList
                              .filter((g) => g.status !== 'Inactive' || Number(g.id) === Number(activeTaxGroupId))
                              .map((g) => (
                                <option key={g.id} value={g.id}>
                                  {g.name} ({Number(g.total_percentage || 0).toFixed(2)}% · {(g.taxes || []).length} tax
                                  {(g.taxes || []).length === 1 ? '' : 'es'})
                                </option>
                              ))}
                          </select>
                        </div>
                        <span className="adm-hint">
                          Choose a Tax Group (e.g. CGST + SGST) or switch back to single fallback mode anytime.
                        </span>
                      </div>

                      <div className={`bs-gst-mode-panel ${!activeTaxGroupId ? 'selected-amber' : ''}`}>
                        <div className="bs-gst-panel-top">
                          <span className="bs-gst-panel-title">
                            <FiPercent /> 2. Default / Fallback Rate
                          </span>
                          <span className={`adm-badge ${!activeTaxGroupId ? 'adm-badge-amber' : 'adm-badge-gray'}`}>
                            <span className="adm-status-dot" />
                            {!activeTaxGroupId ? 'Live Fallback' : 'Standby'}
                          </span>
                        </div>
                        <div className="adm-field" style={{ marginBottom: 8 }}>
                          <label className="adm-label" htmlFor="bs-fallback-rate">
                            Fallback Single Tax Rate (%) *
                          </label>
                          <div className="bs-input-suffix-wrap" style={{ maxWidth: '100%' }}>
                            <input
                              id="bs-fallback-rate"
                              type="number"
                              step="0.01"
                              min="0"
                              max="100"
                              className="adm-input"
                              value={fallbackTax}
                              onChange={(e) => setFallbackTax(e.target.value)}
                              required
                            />
                            <span className="bs-input-suffix">%</span>
                          </div>
                        </div>
                        <div className="bs-gst-quick-rates">
                          {['0', '5', '12', '18', '28'].map((rate) => (
                            <button
                              key={rate}
                              type="button"
                              className={`bs-gst-rate-pill ${Number(fallbackTax) === Number(rate) ? 'active' : ''}`}
                              onClick={() => setFallbackTax(rate)}
                            >
                              {rate}%
                            </button>
                          ))}
                        </div>
                      </div>
                    </div>

                      <div className="bs-gst-submit-wrap" style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 18 }}>
                        <button type="submit" className="adm-btn adm-btn-primary" disabled={savingTaxCfg}>
                          <FiCheckCircle />
                          <span>{savingTaxCfg ? 'Saving…' : 'Save Tax Configuration'}</span>
                        </button>
                      </div>
                    </>
                    );
              })()}
                  </form >
          </section>

          {/* Individual Taxes */}
          <section className="bs-card">
            <div className="bs-card-header">
              <div className="bs-card-title">
                <div className="bs-section-icon">
                  <FiPercent />
                </div>
                <div>
                  <h2>Individual Taxes</h2>
                  <p>Create and manage individual tax rates (e.g., GST, Service Tax, etc.).</p>
                </div>
              </div>
              <button type="button" className="adm-btn adm-btn-primary adm-btn-sm" onClick={() => openTaxModal(null)}>
                <FiPlus />
                <span>Add Tax</span>
              </button>
            </div>

            <div className="bs-table-wrap">
              <table className="bs-table">
                <thead>
                  <tr>
                    <th>Tax Name</th>
                    <th>Rate (%)</th>
                    <th>Status</th>
                    <th style={{ textAlign: 'right' }}>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {!taxesList.length ? (
                    <tr>
                      <td colSpan={4} style={{ textAlign: 'center', padding: 32, color: '#64748b' }}>
                        No individual taxes created yet. Click <strong>+ Add Tax</strong> to add one.
                      </td>
                    </tr>
                  ) : (
                    taxesList.map((t, idx) => {
                      const isActive = (t.status || 'Active') === 'Active';
                      return (
                        <tr key={t.id}>
                          <td>
                            <div className="bs-tax-name">
                              <span className={`bs-tax-icon ${taxToneClasses[idx % 3]}`}>
                                <FiPercent />
                              </span>
                              <span>{t.name}</span>
                            </div>
                          </td>
                          <td>
                            <span className="bs-rate">{fmtPct(t.percentage)}%</span>
                          </td>
                          <td>
                            <span className={`bs-status ${isActive ? 'active' : 'inactive'}`}>
                              <span className="bs-status-dot" />
                              {t.status || 'Active'}
                            </span>
                          </td>
                          <td>
                            <div className="adm-act-group">
                              <button
                                type="button"
                                className="adm-act-btn edit"
                                onClick={() => openTaxModal(t)}
                              >
                                <FiEdit2 /> Edit
                              </button>
                              <button
                                type="button"
                                className="adm-act-btn delete"
                                onClick={() => handleDeleteTax(t)}
                              >
                                <FiTrash2 /> Delete
                              </button>
                            </div>
                          </td>
                        </tr>
                      );
                    })
                  )}
                </tbody>
              </table>
            </div>
          </section>

          {/* Tax Groups */}
          <section className="bs-card">
            <div className="bs-card-header">
              <div className="bs-card-title">
                <div className="bs-section-icon">
                  <FiLayers />
                </div>
                <div>
                  <h2>Tax Groups</h2>
                  <p>Create tax groups to apply multiple taxes together (e.g., GST + Service Charge).</p>
                </div>
              </div>
              <button
                type="button"
                className="adm-btn adm-btn-primary adm-btn-sm"
                onClick={() => openTaxGroupModal(null)}
              >
                <FiPlus />
                <span>Create Tax Group</span>
              </button>
            </div>

            <div className="bs-table-wrap">
              <table className="bs-table">
                <thead>
                  <tr>
                    <th>Group Name</th>
                    <th>Included Taxes</th>
                    <th>Total Rate</th>
                    <th style={{ textAlign: 'right' }}>Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {!taxGroupsList.length ? (
                    <tr>
                      <td colSpan={4} style={{ textAlign: 'center', padding: 32, color: '#64748b' }}>
                        No tax groups created yet. Click <strong>+ Create Tax Group</strong> to combine taxes.
                      </td>
                    </tr>
                  ) : (
                    taxGroupsList.map((g) => {
                      const isCurrentActive = activeTaxGroupId && Number(activeTaxGroupId) === Number(g.id);
                      const isInactive = g.status === 'Inactive';
                      return (
                        <tr key={g.id}>
                          <td>
                            <div style={{ fontWeight: 700, color: '#0f172a' }}>
                              {g.name}
                              {isCurrentActive ? <span className="bs-active-label">Active for Carts</span> : null}
                              {isInactive ? <span className="bs-inactive-label">Inactive</span> : null}
                            </div>
                            {g.description ? (
                              <div style={{ fontSize: 11.5, color: '#64748b', marginTop: 3 }}>{g.description}</div>
                            ) : null}
                            {(g.locations || g.location_ids) ? (
                              <div style={{ marginTop: 4 }}>
                                <LocationBadges item={g} maxVisible={2} />
                              </div>
                            ) : null}
                          </td>
                          <td>
                            <div className="bs-tax-tags">
                              {(g.taxes || []).length > 0 ? (
                                g.taxes.map((tx) => (
                                  <span key={tx.id} className="bs-tax-tag">
                                    {tx.name} ({fmtPct(tx.percentage)}%)
                                  </span>
                                ))
                              ) : (
                                <span style={{ color: '#94a3b8', fontSize: 12 }}>No taxes linked</span>
                              )}
                            </div>
                          </td>
                          <td>
                            <strong style={{ fontSize: 15 }}>{fmtPct(g.total_percentage)}%</strong>
                          </td>
                          <td>
                            <div className="adm-act-group">
                              {!isCurrentActive && !isInactive ? (
                                <button
                                  type="button"
                                  className="adm-act-btn activate"
                                  onClick={() => handleActivateTaxGroup(g.id)}
                                >
                                  <FiCheck /> Set Active
                                </button>
                              ) : null}
                              <button
                                type="button"
                                className="adm-act-btn edit"
                                onClick={() => openTaxGroupModal(g)}
                              >
                                <FiEdit2 /> Edit
                              </button>
                              <button
                                type="button"
                                className="adm-act-btn delete"
                                onClick={() => handleDeleteTaxGroup(g)}
                              >
                                <FiTrash2 /> Delete
                              </button>
                            </div>
                          </td>
                        </tr>
                      );
                    })
                  )}
                </tbody>
              </table>
            </div>
          </section>
        </main>
      )}

      {/* TAB 2: PAYMENT CONFIGURATION */}
      {activeTab === 'payments' && (
        <div>
            <div className="bs-pay-top-actions" style={{ display: 'flex', justifyContent: 'flex-end', marginBottom: 16 }}>
              <button type="button" className="adm-btn adm-btn-primary" onClick={() => openPaymentModal(null)}>
                <FiPlus />
                <span>Add Payment Type</span>
              </button>
            </div>

            <div className="bs-stat-row">
              <div className="bs-stat">
                <div className="bs-stat-label">Total Payment Types</div>
                <div className="bs-stat-val">{paymentMethods.length}</div>
              </div>
              <div className="bs-stat">
                <div className="bs-stat-label">Enabled in POS</div>
                <div className="bs-stat-val" style={{ color: '#2563eb' }}>{posEnabledCount}</div>
              </div>
              <div className="bs-stat">
                <div className="bs-stat-label">Enabled in Smart Ordering</div>
                <div className="bs-stat-val" style={{ color: '#7c3aed' }}>{smartEnabledCount}</div>
              </div>
              <div className="bs-stat">
                <div className="bs-stat-label">Disabled</div>
                <div className="bs-stat-val" style={{ color: '#64748b' }}>{disabledPaymentsCount}</div>
              </div>
            </div>

            <section className="bs-card">
              <div className="bs-card-header">
                <div className="bs-card-title">
                  <div className="bs-section-icon">
                    <FiCreditCard />
                  </div>
                  <div>
                    <h2>Configured Payment Types</h2>
                    <p>Manage checkout tenders across POS and Smart Ordering.</p>
                  </div>
                </div>
              </div>

              <div className="bs-table-wrap">
                <table className="bs-table">
                  <thead>
                    <tr>
                      <th>Order</th>
                      <th>Payment Type</th>
                      <th>Identifier Code</th>
                      <th>Available In</th>
                      <th>Status</th>
                      <th>Active Toggle</th>
                      <th style={{ textAlign: 'right' }}>Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    {paymentsLoading ? (
                      <tr>
                        <td colSpan={7} style={{ textAlign: 'center', padding: 32, color: '#64748b' }}>
                          Loading payment types…
                        </td>
                      </tr>
                    ) : !paymentMethods.length ? (
                      <tr>
                        <td colSpan={7} style={{ textAlign: 'center', padding: 32, color: '#64748b' }}>
                          No payment types configured yet.
                        </td>
                      </tr>
                    ) : (
                      paymentMethods.map((m) => {
                        const isEnabled = Number(m.is_enabled) === 1;
                        const permanent = isPermanentCash(m);
                        const ch = normalizeAvailableIn(m.available_in);
                        const chCls =
                          ch === 'POS' ? 'bs-ch-pos' : ch === 'Smart Ordering' ? 'bs-ch-smart' : 'bs-ch-both';

                        return (
                          <tr key={m.id}>
                            <td>
                              <strong style={{ color: '#64748b' }}>{m.display_order}</strong>
                            </td>
                            <td>
                              <strong>{m.name}</strong>
                              {permanent ? (
                                <span className="bs-permanent-badge">
                                  <FiLock size={11} /> Permanent
                                </span>
                              ) : null}
                              {(m.locations || m.location_ids) ? (
                                <div style={{ marginTop: 4 }}>
                                  <LocationBadges item={m} maxVisible={2} />
                                </div>
                              ) : null}
                            </td>
                            <td>
                              <span className="bs-code-chip">{m.code}</span>
                            </td>
                            <td>
                              <span className={`bs-channel-badge ${chCls}`}>{ch}</span>
                            </td>
                            <td>
                              <span className={`bs-status ${isEnabled ? 'active' : 'inactive'}`}>
                                <span className="bs-status-dot" />
                                {isEnabled ? 'Enabled' : 'Disabled'}
                              </span>
                            </td>
                            <td>
                              <label className="adm-switch">
                                <input
                                  type="checkbox"
                                  checked={isEnabled}
                                  onChange={(e) => handleTogglePayment(m, e.target.checked)}
                                />
                                <span className="adm-switch-slider" />
                              </label>
                            </td>
                            <td>
                              <div className="adm-act-group">
                                <button
                                  type="button"
                                  className="adm-act-btn edit"
                                  onClick={() => openPaymentModal(m)}
                                >
                                  <FiEdit2 /> Edit
                                </button>
                                {permanent ? (
                                  <span
                                    className="adm-badge adm-badge-gray"
                                    title="Cash is permanent and cannot be deleted"
                                  >
                                    <FiLock size={11} /> Protected
                                  </span>
                                ) : (
                                  <button
                                    type="button"
                                    className="adm-act-btn delete"
                                    onClick={() => handleDeletePayment(m)}
                                  >
                                    <FiTrash2 /> Delete
                                  </button>
                                )}
                              </div>
                            </td>
                          </tr>
                        );
                      })
                    )}
                  </tbody>
                </table>
              </div>
            </section>
          </div>
      )}

          {/* TAB 3: ROUND-OFF CONFIGURATION */}
          {activeTab === 'roundoff' && (
            <section className="bs-card" style={{ maxWidth: 840 }}>
              <div className="bs-card-header">
                <div className="bs-card-title">
                  <div className="bs-section-icon">
                    <FiDollarSign />
                  </div>
                  <div>
                    <h2>Order Amount Round-Off Configuration</h2>
                    <p>Configure standard cash rounding rules at checkout.</p>
                  </div>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                  <span style={{ fontSize: 13, fontWeight: 700, color: '#475569' }}>
                    {roundoffEnabled ? 'Enabled' : 'Disabled'}
                  </span>
                  <label className="adm-switch">
                    <input
                      type="checkbox"
                      checked={roundoffEnabled}
                      onChange={(e) => setRoundoffEnabled(e.target.checked)}
                    />
                    <span className="adm-switch-slider" />
                  </label>
                </div>
              </div>

              <div className="bs-gst-content">
                <p className="bs-gst-desc">
                  Automatically adjust the final payable amount on checkout according to standard cash rounding rules. The
                  original amount, round-off adjustment, and final payable amount are recorded separately for every
                  completed order.
                </p>

                <label className="adm-label">Select Round-Off Rule *</label>

                <div className="bs-roundoff-grid">
                  {ROUNDOFF_OPTIONS.map((opt) => {
                    const isSelected = roundoffType === opt.type && roundoffValue === opt.value;
                    const isUp = opt.type === 'Round Up';
                    return (
                      <div
                        key={`${opt.type}-${opt.value}`}
                        role="button"
                        tabIndex={0}
                        className={`bs-roundoff-card ${isSelected ? 'selected' : ''}`}
                        onClick={() => {
                          setRoundoffType(opt.type);
                          setRoundoffValue(opt.value);
                        }}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter' || e.key === ' ') {
                            e.preventDefault();
                            setRoundoffType(opt.type);
                            setRoundoffValue(opt.value);
                          }
                        }}
                      >
                        <input
                          type="radio"
                          name="roundoff_option"
                          checked={isSelected}
                          readOnly
                          style={{ position: 'absolute', top: 14, right: 14, accentColor: '#20b64b' }}
                        />
                        <span className={`bs-ro-tag ${isUp ? 'up' : 'down'}`}>{opt.type}</span>
                        <div className="bs-ro-val">{opt.value}</div>
                        <div className="bs-ro-desc">{opt.desc}</div>
                      </div>
                    );
                  })}
                </div>

                <div className="bs-calc-preview">
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8, marginBottom: 10 }}>
                      <strong style={{ fontSize: 13, color: '#0f172a' }}>Live Calculation Example</strong>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                        <span style={{ fontSize: 12, color: '#64748b' }}>Test amount: $</span>
                        <input
                          type="number"
                          step="0.01"
                          min="0"
                          value={previewTestAmount}
                          onChange={(e) => setPreviewTestAmount(e.target.value)}
                          className="adm-input"
                          style={{ width: 85, padding: '4px 8px', fontSize: 12.5 }}
                        />
                      </div>
                    </div>
                    <div className="bs-calc-row">
                      <span>Original Amount:</span>
                      <span>${roPreview.original.toFixed(2)}</span>
                    </div>
                    <div className="bs-calc-row">
                      <span>Round-Off Adjustment:</span>
                      <span
                        style={{
                          fontWeight: 700,
                          color:
                            roPreview.adjustment > 0
                              ? '#047857'
                              : roPreview.adjustment < 0
                                ? '#b91c1c'
                                : '#64748b',
                        }}
                      >
                        {roPreview.adjustment > 0
                          ? `+$${roPreview.adjustment.toFixed(2)}`
                          : roPreview.adjustment < 0
                            ? `-$${Math.abs(roPreview.adjustment).toFixed(2)}`
                            : '$0.00'}
                      </span>
                    </div>
                    <div className="bs-calc-row">
                      <span>Final Payable Amount:</span>
                      <span>${roPreview.payable.toFixed(2)}</span>
                    </div>
                  </div>

                    <div className="bs-ro-submit-wrap" style={{ marginTop: 22 }}>
                      <button
                        type="button"
                        className="adm-btn adm-btn-primary"
                        disabled={savingRoundoff}
                        onClick={handleSaveRoundoff}
                      >
                        <FiSave />
                        <span>{savingRoundoff ? 'Saving…' : 'Save Round-Off Configuration'}</span>
                      </button>
                    </div>
                  </div>
                </section>
      )}

      {/* TAB 4: CUSTOMER POINTS SETTINGS */}
      {activeTab === 'points' && (
        <section className="bs-card">
          <div className="bs-card-header">
            <div className="bs-card-title">
              <div className="bs-section-icon">
                <FiAward />
              </div>
              <div>
                <h2>Customer Points Settings</h2>
                <p>Configure loyalty points awarded on qualifying completed orders and points-to-currency redemption conversion.</p>
              </div>
            </div>
            <span className="adm-badge adm-badge-green">
              <FiRefreshCw />
              <span>100 Points = ₹{validRedeemRate.toFixed(2)}</span>
            </span>
          </div>

          <form className="bs-gst-content" onSubmit={handleSavePoints}>
            {pointsFormErr ? (
              <div className="adm-alert-error" style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <FiAlertCircle style={{ flexShrink: 0, fontSize: 16 }} />
                <span>{pointsFormErr}</span>
              </div>
            ) : null}

            <div className="bs-pts-banner">
              <div className="bs-pts-banner-left">
                <div className="bs-gst-status-icon">
                  <FiZap />
                </div>
                <div style={{ minWidth: 0 }}>
                  <div className="bs-gst-status-heading">
                    Award {validPtsValue} pts per order (min order ₹{validMinOrder.toFixed(2)}) · 100 pts = ₹{validRedeemRate.toFixed(2)}
                  </div>
                  <div className="bs-gst-status-sub">
                    Loyalty points are credited once per qualifying completed order and can be redeemed across POS checkout.
                  </div>
                </div>
              </div>
              <div className="bs-pts-banner-pills">
                <span className="bs-pts-summary-pill">
                  <FiAward />
                  <span>{validPtsValue} pts / order</span>
                </span>
                <span className="bs-pts-summary-pill">
                  <FiShoppingBag />
                  <span>Min ₹{validMinOrder.toFixed(2)}</span>
                </span>
                <span className="bs-pts-summary-pill">
                  <FiRefreshCw />
                  <span>₹{validRedeemRate.toFixed(2)} / 100 pts</span>
                </span>
              </div>
            </div>

            <div className="bs-pts-fields-grid">
              {/* 1. Points Value */}
              <div className="bs-pts-panel">
                <div className="bs-pts-panel-head">
                  <label className="bs-pts-panel-label" htmlFor="bs-points-value">
                    <span className="bs-pts-mini-icon green">
                      <FiAward />
                    </span>
                    <span>Points Value *</span>
                  </label>
                  <span className="bs-pts-unit-pill">
                    <FiHash /> pts
                  </span>
                </div>
                <div className="bs-pts-input-wrap">
                  <span className="bs-pts-input-icon">
                    <FiAward />
                  </span>
                  <input
                    id="bs-points-value"
                    type="number"
                    inputMode="numeric"
                    min="0"
                    step="1"
                    className="adm-input bs-pts-input"
                    value={pointsValue}
                    onChange={(e) => {
                      setPointsFormErr('');
                      setPointsValue(e.target.value);
                    }}
                    required
                  />
                  <span className="bs-pts-input-suffix">pts</span>
                </div>
                <p className="bs-pts-hint">
                  <FiInfo />
                  <span>Points awarded once per qualifying completed order (default: 100).</span>
                </p>
              </div>

              {/* 2. Minimum Order Amount */}
              <div className="bs-pts-panel">
                <div className="bs-pts-panel-head">
                  <label className="bs-pts-panel-label" htmlFor="bs-points-min-order">
                    <span className="bs-pts-mini-icon blue">
                      <FiShoppingBag />
                    </span>
                    <span>Minimum Order Amount (₹) *</span>
                  </label>
                  <span className="bs-pts-unit-pill">
                    <FiTag /> INR
                  </span>
                </div>
                <div className="bs-pts-input-wrap">
                  <span className="bs-pts-input-icon">
                    <FiShoppingBag />
                  </span>
                  <input
                    id="bs-points-min-order"
                    type="number"
                    inputMode="decimal"
                    min="0"
                    step="0.01"
                    className="adm-input bs-pts-input"
                    value={pointsMinOrder}
                    onChange={(e) => {
                      setPointsFormErr('');
                      setPointsMinOrder(e.target.value);
                    }}
                    required
                  />
                  <span className="bs-pts-input-suffix">₹</span>
                </div>
                <p className="bs-pts-hint">
                  <FiInfo />
                  <span>Minimum completed order amount required to earn points (default: ₹10).</span>
                </p>
              </div>

              {/* 3. Points Redemption Amount */}
              <div className="bs-pts-panel">
                <div className="bs-pts-panel-head">
                  <label className="bs-pts-panel-label" htmlFor="bs-points-redeem-amount">
                    <span className="bs-pts-mini-icon amber">
                      <FiRefreshCw />
                    </span>
                    <span>Redemption Amount (₹ / 100 Pts) *</span>
                  </label>
                  <span className="bs-pts-unit-pill">
                    <FiTrendingUp /> rate
                  </span>
                </div>
                <div className="bs-pts-input-wrap">
                  <span className="bs-pts-input-icon">
                    <FiRefreshCw />
                  </span>
                  <input
                    id="bs-points-redeem-amount"
                    type="number"
                    inputMode="decimal"
                    min="0.01"
                    step="0.01"
                    className="adm-input bs-pts-input"
                    value={pointsRedeemAmount}
                    onChange={(e) => {
                      setPointsFormErr('');
                      setPointsRedeemAmount(e.target.value);
                    }}
                    required
                  />
                  <span className="bs-pts-input-suffix">₹ / 100 pts</span>
                </div>
                <p className="bs-pts-hint">
                  <FiInfo />
                  <span>Currency value equal to 100 Points (e.g. ₹1, ₹1.25, ₹0.50).</span>
                </p>
              </div>
            </div>

            <div className="bs-pts-preview-card">
              <div className="bs-pts-preview-head">
                <div className="bs-pts-preview-title">
                  <FiTrendingUp />
                  <span>Redemption Conversion Preview</span>
                </div>
                <span className="bs-pts-summary-pill">
                  <FiRefreshCw />
                  <span>100 Points = ₹{redeemRateFormulaText}</span>
                </span>
              </div>

              <div className="bs-pts-preview-grid">
                {[100, 200, 500, 1000].map((pts) => {
                  const isHighlight = pts === 1000;
                  const val = ((pts / 100) * validRedeemRate).toFixed(2);
                  return (
                    <div
                      key={pts}
                      className={`bs-pts-tier-card ${isHighlight ? 'highlight' : ''}`}
                    >
                      <div className="bs-pts-tier-pts">
                        <FiAward />
                        <span>{pts.toLocaleString()} Points Value</span>
                      </div>
                      <div className="bs-pts-tier-val">
                        <FiCheckCircle size={15} />
                        <span>₹{val}</span>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>

            <div className="bs-pts-footer">
              <div className="bs-pts-footer-note">
                <FiCheckCircle />
                <span>Saved rates sync directly across POS checkout &amp; loyalty balances.</span>
              </div>
              <button
                type="submit"
                className="adm-btn adm-btn-primary"
                disabled={savingPoints}
              >
                <FiSave />
                <span>{savingPoints ? 'Saving…' : 'Save Points Settings'}</span>
              </button>
            </div>
          </form>
        </section>
      )}

      {/* TAB 5: COMMISSION CONFIGURATION */}
      {activeTab === 'commission' && (
        <section className="bs-card">
          <div className="bs-card-header">
            <div className="bs-card-title">
              <div className="bs-section-icon">
                <FiPercent />
              </div>
              <div>
                <h2>Commission Configuration</h2>
                <p>Enable or disable Business Sales Commission. POS syncs this flag at startup and skips all commission queries when OFF.</p>
              </div>
            </div>
            <span className={`adm-badge ${commModuleEnabled && commEnabled ? 'adm-badge-green' : 'adm-badge-gray'}`}>
              <span className="adm-status-dot" />
              {!commModuleEnabled ? 'Module Disabled' : (commEnabled ? 'Enabled (ON)' : 'Disabled (OFF)')}
            </span>
          </div>

          <form className="bs-gst-content" onSubmit={handleSaveCommission}>
            {commFormErr ? (
              <div className="adm-alert-error" style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <FiAlertCircle style={{ flexShrink: 0, fontSize: 16 }} />
                <span>{commFormErr}</span>
              </div>
            ) : null}

            <div
              className="bs-ro-toggle-row"
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 16,
                padding: '16px 18px',
                borderRadius: 12,
                border: '1px solid #e2e8f0',
                background: commEnabled ? '#f0fdf4' : '#f8fafc',
                marginBottom: 18,
              }}
            >
              <div>
                <div style={{ fontWeight: 700, fontSize: 14.5, color: '#0f172a' }}>
                  Enable Business Sales Commission
                </div>
                <div style={{ fontSize: 12.5, color: '#475569', marginTop: 2 }}>
                  {!commModuleEnabled
                    ? 'Sales Commission Module is turned OFF in Super Admin / Business Details. Enable the module first to activate commission.'
                    : commEnabled
                      ? 'ON — Configure Business Sales Commission rules below; POS sends this enabled flag on completed orders.'
                      : 'OFF — POS stores OFF locally at app startup and omits all commission queries on checkout.'}
                </div>
              </div>
              <label
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 10,
                  cursor: commModuleEnabled ? 'pointer' : 'not-allowed',
                  fontWeight: 600,
                }}
              >
                <input
                  id="bs-comm-enabled"
                  type="checkbox"
                  checked={commModuleEnabled && commEnabled}
                  disabled={!commModuleEnabled}
                  onChange={(e) => setCommEnabled(e.target.checked)}
                  style={{ width: 18, height: 18 }}
                />
                <span>{commModuleEnabled && commEnabled ? 'ON' : 'OFF'}</span>
              </label>
            </div>

            {commModuleEnabled && commEnabled ? (
              <div className="adm-modal-section" style={{ marginBottom: 18 }}>
                <div className="adm-modal-section-title">
                  <FiPercent /> Business Sales Commission Configuration
                </div>

                <div className="adm-field">
                  <label className="adm-label" htmlFor="bs-comm-type">
                    Commission Type
                  </label>
                  <AdminSelect
                    id="bs-comm-type"
                    value={commType}
                    onChange={setCommType}
                    options={[
                      { value: 'None', label: 'None — Use Group / User commission only' },
                      { value: 'Fixed', label: 'Fixed Commission (Flat amount per qualifying order)' },
                      { value: 'Percentage', label: 'Percentage Commission (% on order total)' },
                    ]}
                  />
                </div>

                {commType !== 'None' ? (
                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: 14 }}>
                    <div className="adm-field">
                      <label className="adm-label" htmlFor="bs-comm-min">
                        Minimum Order Amount
                      </label>
                      <input
                        id="bs-comm-min"
                        type="number"
                        min="0"
                        step="0.01"
                        className="adm-input"
                        value={commMinOrder}
                        onChange={(e) => setCommMinOrder(e.target.value)}
                      />
                    </div>

                    {commType === 'Fixed' ? (
                      <div className="adm-field">
                        <label className="adm-label" htmlFor="bs-comm-fixed">
                          Fixed Commission Amount
                        </label>
                        <input
                          id="bs-comm-fixed"
                          type="number"
                          min="0"
                          step="0.01"
                          className="adm-input"
                          value={commFixedAmt}
                          onChange={(e) => setCommFixedAmt(e.target.value)}
                        />
                      </div>
                    ) : (
                      <div className="adm-field">
                        <label className="adm-label" htmlFor="bs-comm-pct">
                          Commission Percentage (%)
                        </label>
                        <input
                          id="bs-comm-pct"
                          type="number"
                          min="0"
                          max="100"
                          step="0.01"
                          className="adm-input"
                          value={commPct}
                          onChange={(e) => setCommPct(e.target.value)}
                        />
                      </div>
                    )}
                  </div>
                ) : null}

                <div className="adm-field" style={{ marginBottom: 0 }}>
                  <label className="adm-label" htmlFor="bs-comm-status">
                    Status
                  </label>
                  <AdminSelect
                    id="bs-comm-status"
                    value={commStatus}
                    onChange={setCommStatus}
                    options={[
                      { value: 'Active', label: 'Active' },
                      { value: 'Inactive', label: 'Inactive' },
                    ]}
                  />
                </div>
              </div>
            ) : null}

            <div className="bs-pts-footer" style={{ flexWrap: 'wrap', gap: 12 }}>
              <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
                {onNavigate ? (
                  <>
                    <button
                      type="button"
                      className="adm-btn adm-btn-secondary"
                      onClick={() => onNavigate('commission-groups')}
                    >
                      <FiLayers />
                      <span>Commission Groups</span>
                    </button>
                    <button
                      type="button"
                      className="adm-btn adm-btn-secondary"
                      onClick={() => onNavigate('users')}
                    >
                      <FiUsers />
                      <span>Users Commission</span>
                    </button>
                  </>
                ) : null}
              </div>
              <button
                type="submit"
                className="adm-btn adm-btn-primary"
                disabled={savingComm || !commModuleEnabled}
              >
                <FiSave />
                <span>{savingComm ? 'Saving…' : 'Save Commission Configuration'}</span>
              </button>
            </div>
          </form>
        </section>
      )}

                {/* MODAL 1: ADD / EDIT INDIVIDUAL TAX */}
                <AdminModal
                  open={taxModalOpen}
                  onClose={() => setTaxModalOpen(false)}
                  title={taxForm.id ? 'Edit Tax' : 'Add Individual Tax'}
                  subtitle="Define a reusable tax component percentage for POS & Smart Ordering."
                  icon={<FiPercent />}
                  iconColor="green"
                  size="sm"
                  footer={
                    <>
                      <button type="button" className="adm-btn adm-btn-secondary" onClick={() => setTaxModalOpen(false)}>
                        <FiX />
                        <span>Cancel</span>
                      </button>
                      <button type="button" className="adm-btn adm-btn-primary" disabled={savingTaxItem} onClick={handleSaveTaxItem}>
                        <FiSave />
                        <span>{savingTaxItem ? 'Saving…' : 'Save Tax'}</span>
                      </button>
                    </>
                  }
                >
                  <form onSubmit={handleSaveTaxItem}>
                    {taxFormErr ? <div className="adm-alert-error">{taxFormErr}</div> : null}

                    <div className="adm-modal-section" style={{ marginBottom: 0 }}>
                      <div className="adm-modal-section-title">
                        <FiPercent /> Individual Tax Rate Details
                      </div>

                      <div className="adm-field">
                        <label className="adm-label" htmlFor="adm-tax-name">
                          <FiTag /> Tax Name *
                        </label>
                        <input
                          id="adm-tax-name"
                          className="adm-input"
                          type="text"
                          placeholder="e.g. CGST, SGST, Service Tax"
                          value={taxForm.name}
                          onChange={(e) => setTaxForm((p) => ({ ...p, name: e.target.value }))}
                          required
                        />
                      </div>

                      <div className="adm-field">
                        <label className="adm-label" htmlFor="adm-tax-pct">
                          <FiPercent /> Percentage (%) *
                        </label>
                        <input
                          id="adm-tax-pct"
                          className="adm-input"
                          type="number"
                          step="0.01"
                          min="0"
                          max="100"
                          placeholder="e.g. 2.50"
                          value={taxForm.percentage}
                          onChange={(e) => setTaxForm((p) => ({ ...p, percentage: e.target.value }))}
                          required
                        />
                      </div>

                      <div className="adm-field" style={{ marginBottom: 0 }}>
                        <label className="adm-label" htmlFor="adm-tax-status">
                          <FiCheckCircle /> Status
                        </label>
                        <AdminSelect
                          id="adm-tax-status"
                          value={taxForm.status}
                          onChange={(val) => setTaxForm((p) => ({ ...p, status: val }))}
                          options={[
                            { value: 'Active', label: 'Active' },
                            { value: 'Inactive', label: 'Inactive' },
                          ]}
                        />
                      </div>
                    </div>
                  </form>
                </AdminModal>

                {/* MODAL 2: ADD / EDIT TAX GROUP */}
                <AdminModal
                  open={groupModalOpen}
                  onClose={() => {
                    setGroupModalOpen(false);
                    setEditingGroupLoc(null);
                  }}
                  title={
                    groupForm.id
                      ? `Edit Tax Group${editingGroupLoc ? ` — ${editingGroupLoc.name}` : ''}`
                      : 'Create Tax Group'
                  }
                  subtitle="Combine multiple individual taxes into one reusable rule."
                  icon={<FiLayers />}
                  iconColor="green"
                  size="md"
                  footer={
                    <>
                      <button
                        type="button"
                        className="adm-btn adm-btn-secondary"
                        onClick={() => {
                          setGroupModalOpen(false);
                          setEditingGroupLoc(null);
                        }}
                      >
                        <FiX />
                        <span>Cancel</span>
                      </button>
                      <button type="button" className="adm-btn adm-btn-primary" disabled={savingGroup} onClick={handleSaveTaxGroup}>
                        <FiSave />
                        <span>{savingGroup ? 'Saving…' : 'Save Tax Group'}</span>
                      </button>
                    </>
                  }
                >
                  <form onSubmit={handleSaveTaxGroup}>
                    {groupFormErr ? <div className="adm-alert-error">{groupFormErr}</div> : null}

                    <EditingLocationBanner location={editingGroupLoc} />

                    {editingGroupLoc ? (
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 10, marginBottom: 14 }}>
                        <AdminCheckbox
                          checked={groupForm.is_default}
                          onChange={(val) => setGroupForm((p) => ({ ...p, is_default: val }))}
                          label="Default Tax Group for this Location"
                        />
                        <AdminCheckbox
                          checked={groupUpdateMaster}
                          onChange={setGroupUpdateMaster}
                          label="Update master group name, description & combined taxes across all locations"
                        />
                      </div>
                    ) : (
                      <div className="adm-modal-section">
                        <LocationPicker
                          mode="multi"
                          includeInactive={Boolean(groupForm.id)}
                          selectedIds={groupForm.location_ids}
                          onChange={(ids) => setGroupForm((p) => ({ ...p, location_ids: ids }))}
                          label="Apply Tax Group in Locations *"
                        />
                      </div>
                    )}

                    <div className="adm-modal-section">
                      <div className="adm-modal-section-title">
                        <FiLayers /> Group Identity
                      </div>

                      <div className="adm-field">
                        <label className="adm-label" htmlFor="adm-tg-name">
                          <FiTag /> Tax Group Name *
                        </label>
                        <input
                          id="adm-tg-name"
                          className="adm-input"
                          type="text"
                          placeholder="e.g. Food GST 5%, Beverage Tax 18%"
                          disabled={Boolean(editingGroupLoc) && !groupUpdateMaster}
                          value={groupForm.name}
                          onChange={(e) => setGroupForm((p) => ({ ...p, name: e.target.value }))}
                          required
                        />
                      </div>

                        <div className="bs-tg-meta-grid">
                          <div className="adm-field" style={{ marginBottom: 0 }}>
                            <label className="adm-label" htmlFor="adm-tg-desc">
                              <FiEdit2 /> Description (Optional)
                            </label>
                            <input
                              id="adm-tg-desc"
                              className="adm-input"
                              type="text"
                              placeholder="Optional notes about where this group applies"
                              disabled={Boolean(editingGroupLoc) && !groupUpdateMaster}
                              value={groupForm.description}
                              onChange={(e) => setGroupForm((p) => ({ ...p, description: e.target.value }))}
                            />
                          </div>

                          <div className="adm-field" style={{ marginBottom: 0 }}>
                            <label className="adm-label" htmlFor="adm-tg-status">
                              <FiCheckCircle /> Status
                            </label>
                            <AdminSelect
                              id="adm-tg-status"
                              value={groupForm.status}
                              onChange={(val) => setGroupForm((p) => ({ ...p, status: val }))}
                              options={[
                                { value: 'Active', label: 'Active' },
                                { value: 'Inactive', label: 'Inactive' },
                              ]}
                            />
                          </div>
                        </div>
                      </div>

                      <div className="adm-modal-section" style={{ marginBottom: 0 }}>
                          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 8, marginBottom: 10 }}>
                            <div className="adm-modal-section-title" style={{ marginBottom: 0 }}>
                              <FiPercent /> Select Taxes to Combine *
                            </div>
                            <span className="adm-badge adm-badge-green">Total: {fmtPct(groupTotalPct)}%</span>
                          </div>
                          <div
                            className="bs-tg-list"
                            style={
                              editingGroupLoc && !groupUpdateMaster
                                ? { opacity: 0.55, pointerEvents: 'none' }
                                : undefined
                            }
                          >
                            {!taxesList.length ? (
                              <div style={{ color: '#6b7280', fontSize: 12.5, padding: 8 }}>
                                No taxes available yet. Please create Individual Taxes first.
                              </div>
                            ) : (
                              taxesList.map((t) => {
                                const checked = groupForm.tax_ids.includes(Number(t.id));
                                return (
                                  <div
                                    key={t.id}
                                    className="bs-tg-item"
                                    style={checked ? { borderColor: '#86efac', background: '#f0fdf4' } : undefined}
                                    onClick={() => toggleGroupTaxId(t.id)}
                                  >
                                    <div onClick={(e) => e.stopPropagation()}>
                                      <AdminCheckbox
                                        checked={checked}
                                        onChange={() => toggleGroupTaxId(t.id)}
                                        label={
                                          <span>
                                            {t.name}
                                            {t.status === 'Inactive' ? (
                                              <span style={{ color: '#b45309', fontSize: 11, marginLeft: 6 }}>(Inactive)</span>
                                            ) : null}
                                          </span>
                                        }
                                      />
                                    </div>
                                    <span style={{ fontSize: 12.5, fontWeight: 700, color: '#16a34a' }}>
                                      {fmtPct(t.percentage)}%
                                    </span>
                                  </div>
                                );
                              })
                            )}
                          </div>
                        </div>
                      </form>
                    </AdminModal>

                    {/* MODAL 3: ADD / EDIT PAYMENT METHOD */}
                    <AdminModal
                      open={paymentModalOpen}
                      onClose={() => {
                        setPaymentModalOpen(false);
                        setEditingPayLoc(null);
                      }}
                      title={
                        paymentForm.id
                          ? `Edit Payment Type${editingPayLoc ? ` — ${editingPayLoc.name}` : ''}`
                          : 'Add Payment Type'
                      }
                      subtitle="Configure tender name, system code, and POS / Smart Ordering availability."
                      icon={<FiCreditCard />}
                      iconColor="green"
                      size="md"
                      footer={
                        <>
                          <button
                            type="button"
                            className="adm-btn adm-btn-secondary"
                            onClick={() => {
                              setPaymentModalOpen(false);
                              setEditingPayLoc(null);
                            }}
                          >
                            <FiX />
                            <span>Cancel</span>
                          </button>
                          <button type="button" className="adm-btn adm-btn-primary" disabled={savingPayment} onClick={handleSavePayment}>
                            <FiSave />
                            <span>{savingPayment ? 'Saving…' : 'Save Payment Type'}</span>
                          </button>
                        </>
                      }
                    >
                      <form onSubmit={handleSavePayment}>
                        {paymentFormErr ? <div className="adm-alert-error">{paymentFormErr}</div> : null}

                        <EditingLocationBanner location={editingPayLoc} />

                        {editingPayLoc && !paymentForm.permanent ? (
                          <div style={{ marginBottom: 14 }}>
                            <AdminCheckbox
                              checked={payUpdateMaster}
                              onChange={setPayUpdateMaster}
                              label="Update master payment name & code across all locations"
                            />
                          </div>
                        ) : !editingPayLoc ? (
                          <div className="adm-modal-section">
                            <LocationPicker
                              mode="multi"
                              includeInactive={false}
                              selectedIds={paymentForm.location_ids}
                              onChange={(ids) => setPaymentForm((p) => ({ ...p, location_ids: ids }))}
                              label="Enabled in Locations *"
                            />
                          </div>
                        ) : null}

                        <div className="adm-field">
                          <label className="adm-label" htmlFor="adm-pay-name">
                            <FiCreditCard /> Payment Type Name *
                          </label>
                          <input
                            id="adm-pay-name"
                            className="adm-input"
                            type="text"
                            placeholder="e.g. Google Pay / PhonePe UPI"
                            value={paymentForm.name}
                            readOnly={paymentForm.permanent || (Boolean(editingPayLoc) && !payUpdateMaster)}
                            onChange={(e) => setPaymentForm((p) => ({ ...p, name: e.target.value }))}
                            style={
                              paymentForm.permanent || (Boolean(editingPayLoc) && !payUpdateMaster)
                                ? { background: '#f8fafc', color: '#64748b' }
                                : undefined
                            }
                            required
                          />
                          {paymentForm.permanent ? (
                            <span className="adm-hint" style={{ color: '#b45309' }}>
                              Cash is a permanent payment type — its name and code cannot be changed or deleted.
                            </span>
                          ) : null}
                        </div>

                        <div className="adm-field">
                          <label className="adm-label" htmlFor="adm-pay-code">
                            <FiTag /> System Code / Identifier *
                          </label>
                          <input
                            id="adm-pay-code"
                            className="adm-input"
                            type="text"
                            placeholder="e.g. upi_custom"
                            value={paymentForm.code}
                            readOnly={paymentForm.permanent || (Boolean(editingPayLoc) && !payUpdateMaster)}
                            onChange={(e) => setPaymentForm((p) => ({ ...p, code: e.target.value }))}
                            style={
                              paymentForm.permanent || (Boolean(editingPayLoc) && !payUpdateMaster)
                                ? { background: '#f8fafc', color: '#64748b' }
                                : undefined
                            }
                            required
                          />
                          <span className="adm-hint">Unique alphanumeric code (lowercase, no spaces).</span>
                        </div>

                        <div className="adm-field">
                          <label className="adm-label">
                            <FiLayers /> Display Payment Type In *
                          </label>
                          <div className="bs-channel-grid">
                            {[
                              { value: 'POS', title: 'POS', sub: 'POS checkout only' },
                              { value: 'Smart Ordering', title: 'Smart Ordering', sub: 'Customer app only' },
                              { value: 'Both', title: 'Both', sub: 'POS & Smart Ordering' },
                            ].map((opt) => {
                              const selected = paymentForm.available_in === opt.value;
                              return (
                                <label
                                  key={opt.value}
                                  className={`bs-channel-opt ${selected ? 'selected' : ''}`}
                                  onClick={() => setPaymentForm((p) => ({ ...p, available_in: opt.value }))}
                                >
                                  <span className="bs-channel-opt-title">{opt.title}</span>
                                  <span className="bs-channel-opt-sub">{opt.sub}</span>
                                </label>
                              );
                            })}
                          </div>
                        </div>

                        <div className="adm-field">
                          <label className="adm-label" htmlFor="adm-pay-order">
                            Display Order (Sort Index)
                          </label>
                          <input
                            id="adm-pay-order"
                            className="adm-input"
                            type="number"
                            min="0"
                            value={paymentForm.display_order}
                            onChange={(e) => setPaymentForm((p) => ({ ...p, display_order: e.target.value }))}
                          />
                        </div>

                        <AdminCheckbox
                          checked={paymentForm.is_enabled}
                          onChange={(checked) => setPaymentForm((p) => ({ ...p, is_enabled: checked }))}
                          label="Enabled (Active in selected platforms)"
                        />
                      </form>
                    </AdminModal>

                    <LocationEditSelectorModal
                      open={Boolean(groupLocTarget)}
                      entityTitle={groupLocTarget ? `Edit Tax Group — ${groupLocTarget.name || ''}` : ''}
                      record={groupLocTarget}
                      fields={[
                        { name: 'status', label: 'Status', type: 'select', options: ['Active', 'Inactive'], defaultValue: 'Active' },
                        { name: 'is_default', label: 'Default Tax Group for this Location', type: 'checkbox', valueType: 'int', defaultValue: 0 },
                      ]}
                      getBaseValues={(rec, srcLocId) => {
                        const eff = getEffectiveValuesForLocation(rec, srcLocId);
                        return {
                          status: eff.status === 'Inactive' ? 'Inactive' : 'Active',
                          is_default: eff.is_default ? 1 : 0,
                        };
                      }}
                      getLocationSummary={(_loc, ov) => {
                        const eff = ov || groupLocTarget || {};
                        return `${eff.status || 'Active'}${eff.is_default ? ' · Default' : ''}`;
                      }}
                      onSelectLocation={(loc) => {
                        const g = groupLocTarget;
                        setGroupLocTarget(null);
                        openTaxGroupFormForLocation(g, loc);
                      }}
                      onAssignLocations={async (assignments, sourceLocId) => {
                        const g = groupLocTarget;
                        const data = await AdminApi.put(`/api/taxes/groups/${g.id}${bizQuery}`, {
                          business_id: businessId,
                          edit_scope: 'assign_locations',
                          source_location_id: sourceLocId,
                          new_location_assignments: assignments,
                        });
                        if (Array.isArray(data.tax_groups)) setTaxGroupsList(data.tax_groups);
                        if (data.active_tax_group_id !== undefined) {
                          setActiveTaxGroupId(data.active_tax_group_id ? Number(data.active_tax_group_id) : null);
                        }
                        toast('Tax group assigned to selected location(s).', 'success');
                        setGroupLocTarget(null);
                      }}
                      onClose={() => setGroupLocTarget(null)}
                    />

                    <LocationEditSelectorModal
                      open={Boolean(payLocTarget)}
                      entityTitle={payLocTarget ? `Edit Payment Type — ${payLocTarget.name || ''}` : ''}
                      record={payLocTarget}
                      fields={[
                        { name: 'is_enabled', label: 'Enabled at Location', type: 'checkbox', valueType: 'int', defaultValue: 1 },
                        { name: 'display_order', label: 'Display Order', type: 'number', min: 0, step: 1, defaultValue: 1 },
                        { name: 'available_in', label: 'Available In', type: 'select', options: ['POS', 'Smart Ordering', 'Both'], defaultValue: 'Both' },
                      ]}
                      getBaseValues={(rec, srcLocId) => {
                        const eff = getEffectiveValuesForLocation(rec, srcLocId);
                        return {
                          is_enabled: Number(eff.is_enabled) === 1 || eff.is_enabled === true ? 1 : 0,
                          display_order:
                            eff.display_order !== undefined && eff.display_order !== null ? eff.display_order : 1,
                          available_in: eff.available_in || 'Both',
                        };
                      }}
                      getLocationSummary={(_loc, ov) => {
                        const eff = ov || payLocTarget || {};
                        const en = Number(eff.is_enabled) === 1 || eff.is_enabled === true;
                        return `${en ? 'Enabled' : 'Disabled'} · ${eff.available_in || 'Both'} · Order: ${eff.display_order ?? 0}`;
                      }}
                      onSelectLocation={(loc) => {
                        const m = payLocTarget;
                        setPayLocTarget(null);
                        openPaymentFormForLocation(m, loc);
                      }}
                      onAssignLocations={async (assignments, sourceLocId) => {
                        const m = payLocTarget;
                        await AdminApi.put(`/api/payment-methods/${m.id}${bizQuery}`, {
                          business_id: businessId,
                          edit_scope: 'assign_locations',
                          source_location_id: sourceLocId,
                          new_location_assignments: assignments,
                        });
                        toast('Payment type assigned to selected location(s).', 'success');
                        setPayLocTarget(null);
                        loadPaymentMethods();
                      }}
                      onClose={() => setPayLocTarget(null)}
                    />
                  </div>
                  );
}
