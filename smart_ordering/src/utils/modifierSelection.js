import { round2 } from './pricing';

export function formatCurrency(value) {
  return `₹${round2(value).toFixed(2)}`;
}

/**
 * Returns active Modifier Sets with active modifiers for a product,
 * matching POS Frontend `ProductCatalog.getModifierSetsForProduct`.
 */
export function getSelectableModifierSets(product) {
  if (!product || !Array.isArray(product.modifier_sets)) return [];
  const out = [];
  for (const rawSet of product.modifier_sets) {
    if (!rawSet) continue;
    if (String(rawSet.status || 'Active').trim().toLowerCase() === 'inactive') {
      continue;
    }
    const rawMods = Array.isArray(rawSet.modifiers) ? rawSet.modifiers : [];
    const activeMods = [];
    for (const m of rawMods) {
      if (!m) continue;
      if (String(m.status || 'Active').trim().toLowerCase() === 'inactive') {
        continue;
      }
      const modId = parseInt(m.modifier_id ?? m.id, 10);
      if (!Number.isFinite(modId) || modId <= 0) continue;
      const name = String(m.modifier_name ?? m.name ?? '').trim();
      if (!name) continue;
      activeMods.push({
        id: modId,
        modifier_id: modId,
        name,
        price: round2(parseFloat(m.price) || 0),
        status: 'Active',
      });
    }
    if (activeMods.length === 0) continue;

    const minSel = Math.max(0, parseInt(rawSet.min_selection, 10) || 0);
    const parsedMax = parseInt(rawSet.max_selection, 10);
    const maxSel = Math.max(1, minSel, Number.isFinite(parsedMax) ? parsedMax : 1);

    out.push({
      id: parseInt(rawSet.id, 10),
      name: String(rawSet.name || 'Options').trim(),
      min_selection: minSel,
      max_selection: maxSel,
      status: 'Active',
      modifiers: activeMods,
    });
  }
  return out;
}

/**
 * Matches POS Frontend `ProductCatalog.hasCustomizationsForProduct`.
 * Products returning false are added directly to the cart without opening a modal.
 */
export function hasProductCustomizations(product) {
  if (!product) return false;
  if (product.product_type === 'combo') return true;
  if (getSelectableModifierSets(product).length > 0) return true;
  if (
    product.product_type === 'modifier' &&
    Array.isArray(product.modifiers) &&
    product.modifiers.length > 0
  ) {
    return true;
  }
  return false;
}

/**
 * Matches POS Frontend `ModifierSetModel.rulesSummary`.
 */
export function formatSetRulesSummary(set) {
  const minSel = Math.max(0, parseInt(set?.min_selection, 10) || 0);
  const maxSel = Math.max(1, parseInt(set?.max_selection, 10) || 1);
  if (minSel <= 0) {
    return `Optional · Max ${maxSel}`;
  }
  if (minSel === maxSel) {
    return `Required · Select ${minSel}`;
  }
  return `Required · ${minSel}–${maxSel}`;
}

/**
 * Validates and extracts structured modifier entries from `{ [setId]: { [modId]: qty } }`,
 * matching POS Frontend `_validateProductSetsSelection`.
 */
export function validateModifierSetsSelection({
  sets = [],
  qtyBySetAndMod = {},
  includedProduct = null,
}) {
  const errorsBySetId = {};
  const entries = [];
  let extrasTotal = 0;

  for (const s of sets) {
    const modMap = qtyBySetAndMod[s.id] || {};
    let totalQty = 0;
    for (const q of Object.values(modMap)) {
      totalQty += Math.max(0, parseInt(q, 10) || 0);
    }

    if (totalQty < s.min_selection) {
      errorsBySetId[s.id] = `Select at least ${s.min_selection} option(s) in "${s.name}".`;
    } else if (totalQty > s.max_selection) {
      errorsBySetId[s.id] = `You can select at most ${s.max_selection} option(s) in "${s.name}".`;
    }

    for (const mod of s.modifiers || []) {
      const q = Math.max(0, parseInt(modMap[mod.id], 10) || 0);
      if (q <= 0) continue;
      const unitPrice = round2(mod.price);
      extrasTotal = round2(extrasTotal + unitPrice * q);
      entries.push({
        modifier_set_id: s.id,
        modifier_set_name: s.name,
        modifier_id: mod.id,
        modifier_name: mod.name,
        unit_price: unitPrice,
        quantity: q,
        ...(includedProduct
          ? {
              included_product_id: parseInt(includedProduct.id ?? includedProduct.item_product_id, 10),
              included_product_name: String(includedProduct.name || '').trim(),
              included_product_price: round2(parseFloat(includedProduct.price) || 0),
            }
          : {}),
      });
    }
  }

  return {
    valid: Object.keys(errorsBySetId).length === 0,
    errorsBySetId,
    entries,
    extrasTotal: round2(extrasTotal),
  };
}

/**
 * Canonical cart key matching POS Frontend `cartSignatureV2`.
 */
export function buildCartSignature({
  product,
  unitPrice,
  modifierEntries = [],
  comboSelections = [],
  legacyModifiers = [],
}) {
  const priceStr = round2(unitPrice).toFixed(2);
  const pid = product?.id ?? product?.product_id;

  if (Array.isArray(comboSelections) && comboSelections.length > 0) {
    const parts = comboSelections.map((ci, idx) => {
      const ciPid = ci.included_product_id ?? ci.product_id ?? ci.id;
      const modParts = (ci.modifiers || [])
        .map(
          (m) =>
            `${m.included_product_id ?? ciPid}:${m.modifier_set_id ?? 0}:${m.modifier_id ?? 0}:${m.modifier_name}x${m.quantity}@${round2(m.unit_price).toFixed(2)}`
        )
        .sort();
      return `C${idx}:${ciPid}[${modParts.join(',')}]`;
    });
    return `${pid}|${parts.join(';')}|${priceStr}`;
  }

  if (Array.isArray(modifierEntries) && modifierEntries.length > 0) {
    const modParts = modifierEntries
      .map(
        (m) =>
          `${m.modifier_set_id ?? 0}:${m.modifier_id ?? 0}:${m.modifier_name}x${m.quantity}@${round2(m.unit_price).toFixed(2)}`
      )
      .sort();
    return `${pid}|M[${modParts.join(',')}]|${priceStr}`;
  }

  const legacyNames = (legacyModifiers || [])
    .map((m) => String(m.name || '').trim())
    .filter(Boolean)
    .sort();
  if (legacyNames.length > 0) {
    return `${pid}|${legacyNames.join(',')}|${priceStr}`;
  }

  const suffix = product?.product_type === 'combo' ? 'combo' : 'item';
  return `${pid}__${suffix}`;
}

/**
 * Formats canonical multiline `product_name` matching POS Frontend `formatOrderItemDisplayName`
 * so Kitchen Mode, Kitchen Tickets, and POS receipts display Smart Ordering items identically.
 */
export function formatOrderItemDisplayName({
  product,
  productName,
  productType,
  modifierEntries = [],
  comboSelections = [],
  comboItems = [],
  legacyModifiers = [],
  formatPrice = formatCurrency,
}) {
  const baseName = String(product?.name ?? productName ?? 'Product').split('\n')[0].trim() || 'Product';
  const isCombo = (product?.product_type ?? productType) === 'combo';
  const lines = [baseName];

  if (isCombo) {
    if (Array.isArray(comboSelections) && comboSelections.length > 0) {
      for (const ci of comboSelections) {
        const ciName = String(ci.included_product_name ?? ci.name ?? '').trim();
        if (!ciName) continue;
        lines.push(`> ${ciName}`);
        for (const m of ci.modifiers || []) {
          const qtySuffix = m.quantity > 1 ? ` x${m.quantity}` : '';
          const totalPerUnit = round2((parseFloat(m.unit_price) || 0) * (parseInt(m.quantity, 10) || 1));
          const priceNote = (parseFloat(m.unit_price) || 0) > 0 ? ` (+${formatPrice(totalPerUnit)})` : '';
          lines.push(`  • ${m.modifier_name}${qtySuffix}${priceNote}`);
        }
      }
      return lines.join('\n');
    }
    const items = product?.combo_items ?? comboItems ?? [];
    for (const ci of items) {
      if (ci?.name) lines.push(`> ${ci.name}`);
    }
    return lines.join('\n');
  }

  if (Array.isArray(modifierEntries) && modifierEntries.length > 0) {
    for (const m of modifierEntries) {
      const qtySuffix = m.quantity > 1 ? ` (x${m.quantity})` : '';
      const totalPerUnit = round2((parseFloat(m.unit_price) || 0) * (parseInt(m.quantity, 10) || 1));
      const priceNote = (parseFloat(m.unit_price) || 0) > 0 ? ` (+${formatPrice(totalPerUnit)})` : '';
      lines.push(`• ${m.modifier_name}${qtySuffix}${priceNote}`);
    }
    return lines.join('\n');
  }

  if (Array.isArray(legacyModifiers) && legacyModifiers.length > 0) {
    const counts = new Map();
    const prices = new Map();
    for (const m of legacyModifiers) {
      const name = String(m.name || '').trim();
      if (!name) continue;
      counts.set(name, (counts.get(name) || 0) + 1);
      prices.set(name, parseFloat(m.price) || 0);
    }
    for (const [name, qty] of counts.entries()) {
      const p = prices.get(name) || 0;
      const qtySuffix = qty > 1 ? ` (x${qty})` : '';
      const priceNote = p > 0 ? ` (+${formatPrice(round2(p * qty))})` : '';
      lines.push(`• ${name}${qtySuffix}${priceNote}`);
    }
  }

  return lines.join('\n');
}

/**
 * Serializes a cart item into the backend `/api/orders` / `/api/orders/append-table` /
 * `/api/orders/takeaway` payload matching POS Frontend `_buildItemsPayload`.
 */
export function buildOrderItemPayload(cartItem) {
  const isCombo = cartItem.product_type === 'combo';
  const modifierEntries = Array.isArray(cartItem.modifier_entries) ? cartItem.modifier_entries : [];
  const comboSelections = Array.isArray(cartItem.combo_selections) ? cartItem.combo_selections : [];
  const legacyModifiers = Array.isArray(cartItem.modifiers) ? cartItem.modifiers : [];

  const displayName = formatOrderItemDisplayName({
    productName: cartItem.product_name,
    productType: cartItem.product_type,
    modifierEntries,
    comboSelections,
    comboItems: cartItem.combo_items || [],
    legacyModifiers,
  });

  let modifiersPayload = null;
  if (!isCombo) {
    if (modifierEntries.length > 0) {
      modifiersPayload = modifierEntries.map((m) => ({
        ...(m.modifier_set_id != null ? { modifier_set_id: m.modifier_set_id } : {}),
        ...(m.modifier_set_name != null ? { modifier_set_name: m.modifier_set_name } : {}),
        ...(m.modifier_id != null ? { modifier_id: m.modifier_id } : {}),
        modifier_name: m.modifier_name,
        unit_price: round2(m.unit_price),
        quantity: Math.max(1, parseInt(m.quantity, 10) || 1),
      }));
    } else if (legacyModifiers.length > 0) {
      const counts = new Map();
      for (const m of legacyModifiers) {
        const key = `${m.id ?? ''}|${m.name}`;
        const prev = counts.get(key);
        counts.set(key, { mod: m, qty: (prev?.qty ?? 0) + 1 });
      }
      modifiersPayload = Array.from(counts.values()).map(({ mod, qty }) => ({
        ...(mod.id && Number(mod.id) > 0 ? { modifier_id: parseInt(mod.id, 10) } : {}),
        modifier_name: mod.name,
        unit_price: round2(mod.price),
        quantity: qty,
      }));
    }
  }

  return {
    product_id: cartItem.product_id,
    product_name: displayName,
    product_type: cartItem.product_type || 'normal',
    base_price: round2(cartItem.base_price ?? cartItem.unitPrice),
    quantity: cartItem.quantity,
    price: round2(cartItem.unitPrice),
    total: round2(cartItem.total),
    ...(modifiersPayload ? { modifiers: modifiersPayload } : {}),
    ...(isCombo && comboSelections.length > 0
      ? {
          combo_selections: comboSelections.map((ci) => ({
            included_product_id: ci.included_product_id,
            included_product_name: ci.included_product_name,
            included_product_price: round2(ci.included_product_price),
            modifiers: (ci.modifiers || []).map((m) => ({
              ...(m.modifier_set_id != null ? { modifier_set_id: m.modifier_set_id } : {}),
              ...(m.modifier_set_name != null ? { modifier_set_name: m.modifier_set_name } : {}),
              ...(m.modifier_id != null ? { modifier_id: m.modifier_id } : {}),
              modifier_name: m.modifier_name,
              unit_price: round2(m.unit_price),
              quantity: Math.max(1, parseInt(m.quantity, 10) || 1),
              included_product_id: ci.included_product_id,
              included_product_name: ci.included_product_name,
              included_product_price: round2(ci.included_product_price),
            })),
          })),
        }
      : {}),
  };
}

/**
 * Extracts structured display lines for submitted order items (`CurrentOrderView`,
 * `OrdersView`, `TakeawayOrderSuccessView`) matching POS Frontend `ReceiptItem`.
 */
export function extractOrderItemDisplay(item) {
  const rawName = String(item?.product_name || 'Product');
  const splitLines = rawName.split('\n');
  const mainName = splitLines[0].trim() || 'Product';
  const subLines = [];

  for (let i = 1; i < splitLines.length; i += 1) {
    const line = splitLines[i].replace(/\s+$/, '');
    if (line.trim()) subLines.push(line);
  }

  if (subLines.length === 0) {
    if (Array.isArray(item?.combo_items) && item.combo_items.length > 0) {
      for (const ci of item.combo_items) {
        if (ci?.name) subLines.push(`> ${ci.name}`);
        for (const m of ci?.modifiers || []) {
          const qty = parseInt(m.quantity, 10) || 1;
          const totalPrice = round2((parseFloat(m.unit_price) || 0) * qty);
          const qtyTxt = qty > 1 ? ` x${qty}` : '';
          const priceTxt = (parseFloat(m.unit_price) || 0) > 0 ? ` (+${formatCurrency(totalPrice)})` : '';
          subLines.push(`  • ${m.modifier_name}${qtyTxt}${priceTxt}`);
        }
      }
    } else if (Array.isArray(item?.modifiers) && item.modifiers.length > 0) {
      for (const m of item.modifiers) {
        if (m.included_product_id != null) continue;
        const name = String(m.modifier_name ?? m.name ?? '').trim();
        if (!name) continue;
        const qty = parseInt(m.quantity, 10) || 1;
        const unitP = parseFloat(m.unit_price ?? m.price) || 0;
        const qtyTxt = qty > 1 ? ` (x${qty})` : '';
        const priceTxt = unitP > 0 ? ` (+${formatCurrency(round2(unitP * qty))})` : '';
        subLines.push(`• ${name}${qtyTxt}${priceTxt}`);
      }
    }
  }

  return { mainName, subLines };
}
