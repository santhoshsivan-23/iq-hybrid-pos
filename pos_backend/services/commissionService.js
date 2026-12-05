/**
 * Sales Commission Calculation Service.
 *
 * Implements strict multi-tenant, idempotent commission computation when a POS
 * order (Dine-In or Quick Sale) transitions to `Completed`:
 *
 * Priority chain per item / order:
 *   1. Product-based Commission Group (`commission_group_products`)
 *   2. Category-based Commission Group (`commission_group_categories`)
 *   3. Staff member's configured percentage (`users.sales_commission_percentage`)
 *   4. Business-wide `sales_commission_configs` fallback (Fixed / Percentage + min order)
 *   5. Otherwise `0.00`
 *
 * Immutable ledger rows are written into `order_commissions` and summary fields
 * onto `orders`. Changing settings or processing refunds never alters past entries.
 */

const round2 = (n) =>
  Math.round(((parseFloat(n) || 0) + Number.EPSILON) * 100) / 100;

async function tableExists(runner, tableName) {
  const [rows] = await runner.execute(
    `SELECT 1 FROM INFORMATION_SCHEMA.TABLES
      WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? LIMIT 1`,
    [tableName]
  );
  return rows.length > 0;
}

async function loadActiveRulesForBusiness(runner, businessId) {
  const productGroupMap = new Map();
  const categoryGroupMap = new Map();

  const hasGroups = await tableExists(runner, 'commission_groups');
  if (hasGroups) {
    if (await tableExists(runner, 'commission_group_products')) {
      const [prodRows] = await runner.execute(
        `SELECT cgp.product_id,
                cg.id AS group_id,
                cg.name AS group_name,
                cg.commission_type,
                cg.minimum_order_amount,
                cg.commission_value
           FROM commission_group_products cgp
           INNER JOIN commission_groups cg ON cg.id = cgp.commission_group_id
          WHERE cgp.business_id = ?
            AND cg.business_id = ?
            AND cg.target_type = 'Product'
            AND cg.status = 'Active'
            AND cg.is_deleted = 0
          ORDER BY cg.id ASC`,
        [businessId, businessId]
      );
      for (const r of prodRows) {
        const pid = Number(r.product_id);
        if (!productGroupMap.has(pid)) {
          productGroupMap.set(pid, {
            id: Number(r.group_id),
            name: r.group_name,
            commission_type: r.commission_type,
            minimum_order_amount: round2(r.minimum_order_amount),
            commission_value: round2(r.commission_value),
          });
        }
      }
    }

    if (await tableExists(runner, 'commission_group_categories')) {
      const [catRows] = await runner.execute(
        `SELECT cgc.category_id,
                cg.id AS group_id,
                cg.name AS group_name,
                cg.commission_type,
                cg.minimum_order_amount,
                cg.commission_value
           FROM commission_group_categories cgc
           INNER JOIN commission_groups cg ON cg.id = cgc.commission_group_id
          WHERE cgc.business_id = ?
            AND cg.business_id = ?
            AND cg.target_type = 'Category'
            AND cg.status = 'Active'
            AND cg.is_deleted = 0
          ORDER BY cg.id ASC`,
        [businessId, businessId]
      );
      for (const r of catRows) {
        const cid = Number(r.category_id);
        if (!categoryGroupMap.has(cid)) {
          categoryGroupMap.set(cid, {
            id: Number(r.group_id),
            name: r.group_name,
            commission_type: r.commission_type,
            minimum_order_amount: round2(r.minimum_order_amount),
            commission_value: round2(r.commission_value),
          });
        }
      }
    }
  }

  let businessConfig = null;
  if (await tableExists(runner, 'sales_commission_configs')) {
    const [cfgRows] = await runner.execute(
      `SELECT commission_type, minimum_order_amount, fixed_commission_amount, commission_percentage, status
         FROM sales_commission_configs
        WHERE business_id = ? LIMIT 1`,
      [businessId]
    );
    if (cfgRows.length > 0 && cfgRows[0].status === 'Active' && cfgRows[0].commission_type !== 'None') {
      businessConfig = {
        commission_type: cfgRows[0].commission_type,
        minimum_order_amount: round2(cfgRows[0].minimum_order_amount),
        fixed_commission_amount: round2(cfgRows[0].fixed_commission_amount),
        commission_percentage: round2(cfgRows[0].commission_percentage),
      };
    }
  }

  return { productGroupMap, categoryGroupMap, businessConfig };
}

/**
 * Calculates and atomically persists order commission onto `orders` and
 * `order_commissions` inside the caller's SQL transaction `conn`.
 *
 * Idempotent: returns immediately if `commission_calculated_at` or existing
 * `order_commissions` entries are already recorded for this order.
 */
async function calculateAndPersistOrderCommission(
  conn,
  { orderId, businessId, userId = null, username = null, orderTotal = null }
) {
  const cleanBiz = businessId ? String(businessId).trim() : '';
  const numericOrderId = parseInt(orderId, 10);
  if (!conn || !cleanBiz || !Number.isFinite(numericOrderId) || numericOrderId <= 0) {
    return { calculated: false, skipped: true, reason: 'invalid_args' };
  }

  // Ensure commission schema tables exist before proceeding
  if (!(await tableExists(conn, 'order_commissions'))) {
    return { calculated: false, skipped: true, reason: 'schema_missing' };
  }

  // Lock the completed order row in `orders`
  const [ordRows] = await conn.execute(
    `SELECT id, business_id, order_status, grand_total, subtotal, user_id, username, commission_calculated_at
       FROM orders
      WHERE id = ? AND business_id = ?
      LIMIT 1 FOR UPDATE`,
    [numericOrderId, cleanBiz]
  );

  if (ordRows.length === 0) {
    return { calculated: false, skipped: true, reason: 'order_not_in_orders' };
  }

  const orderRec = ordRows[0];
  if (orderRec.order_status !== 'Completed') {
    return { calculated: false, skipped: true, reason: 'not_completed' };
  }

  if (orderRec.commission_calculated_at !== null && orderRec.commission_calculated_at !== undefined) {
    return { calculated: false, skipped: true, reason: 'already_calculated' };
  }

  const [existingLedger] = await conn.execute(
    `SELECT id FROM order_commissions WHERE business_id = ? AND order_id = ? LIMIT 1`,
    [cleanBiz, numericOrderId]
  );
  if (existingLedger.length > 0) {
    return { calculated: false, skipped: true, reason: 'ledger_already_exists' };
  }

  const resolvedUserId =
    orderRec.user_id != null ? Number(orderRec.user_id) : (userId != null ? Number(userId) : null);
  let resolvedUsername = orderRec.username || username || null;
  let staffCommissionPct = null;

  if (resolvedUserId != null && Number.isFinite(resolvedUserId)) {
    const [uRows] = await conn.execute(
      `SELECT id, username, sales_commission_percentage
         FROM users
        WHERE id = ? AND business_id = ? LIMIT 1`,
      [resolvedUserId, cleanBiz]
    );
    if (uRows.length > 0) {
      resolvedUsername = uRows[0].username || resolvedUsername;
      if (uRows[0].sales_commission_percentage !== null && uRows[0].sales_commission_percentage !== undefined) {
        const parsedStaffPct = parseFloat(uRows[0].sales_commission_percentage);
        if (Number.isFinite(parsedStaffPct) && parsedStaffPct >= 0) {
          staffCommissionPct = round2(parsedStaffPct);
        }
      }
    }
  }

  const orderTotalBasis = round2(
    Math.max(0, Number(orderTotal != null ? orderTotal : (orderRec.grand_total ?? orderRec.subtotal ?? 0)))
  );

  const [itemRows] = await conn.execute(
    `SELECT oi.id AS order_item_id,
            oi.product_id,
            oi.product_name,
            oi.quantity,
            oi.price,
            oi.total,
            p.category_id,
            c.name AS category_name
       FROM order_items oi
       LEFT JOIN products p ON p.id = oi.product_id AND p.business_id = ?
       LEFT JOIN categories c ON c.id = p.category_id AND c.business_id = ?
      WHERE oi.order_id = ?
      ORDER BY oi.id ASC`,
    [cleanBiz, cleanBiz, numericOrderId]
  );

  const { productGroupMap, categoryGroupMap, businessConfig } = await loadActiveRulesForBusiness(
    conn,
    cleanBiz
  );

  const ledgerEntries = [];
  let ungroupedItemsTotal = 0;

  for (const item of itemRows) {
    const qty = Math.max(1, parseInt(item.quantity, 10) || 1);
    const lineAmount = round2(
      Math.max(0, item.total != null ? Number(item.total) : Number(item.price || 0) * qty)
    );
    const prodId = item.product_id != null ? Number(item.product_id) : null;
    const catId = item.category_id != null ? Number(item.category_id) : null;

    // Tier 1: Product-based Commission Group
    const prodGroup = prodId != null ? productGroupMap.get(prodId) : null;
    if (prodGroup) {
      const meetsMin = orderTotalBasis >= prodGroup.minimum_order_amount;
      const earned = !meetsMin
        ? 0
        : prodGroup.commission_type === 'Fixed'
          ? round2(prodGroup.commission_value * qty)
          : round2(lineAmount * (prodGroup.commission_value / 100));

      ledgerEntries.push({
        order_item_id: item.order_item_id,
        product_id: prodId,
        product_name: item.product_name || null,
        category_id: catId,
        category_name: item.category_name || null,
        commission_group_id: prodGroup.id,
        group_name: prodGroup.name,
        rule_source: 'product_group',
        commission_type: prodGroup.commission_type,
        minimum_order_amount: prodGroup.minimum_order_amount,
        configured_value: prodGroup.commission_value,
        eligible_amount: lineAmount,
        commission_amount: earned,
      });
      continue;
    }

    // Tier 2: Category-based Commission Group
    const catGroup = catId != null ? categoryGroupMap.get(catId) : null;
    if (catGroup) {
      const meetsMin = orderTotalBasis >= catGroup.minimum_order_amount;
      const earned = !meetsMin
        ? 0
        : catGroup.commission_type === 'Fixed'
          ? round2(catGroup.commission_value * qty)
          : round2(lineAmount * (catGroup.commission_value / 100));

      ledgerEntries.push({
        order_item_id: item.order_item_id,
        product_id: prodId,
        product_name: item.product_name || null,
        category_id: catId,
        category_name: item.category_name || null,
        commission_group_id: catGroup.id,
        group_name: catGroup.name,
        rule_source: 'category_group',
        commission_type: catGroup.commission_type,
        minimum_order_amount: catGroup.minimum_order_amount,
        configured_value: catGroup.commission_value,
        eligible_amount: lineAmount,
        commission_amount: earned,
      });
      continue;
    }

    // Tier 3: Staff Member's Percentage Commission
    if (staffCommissionPct !== null) {
      const earned = round2(lineAmount * (staffCommissionPct / 100));
      ledgerEntries.push({
        order_item_id: item.order_item_id,
        product_id: prodId,
        product_name: item.product_name || null,
        category_id: catId,
        category_name: item.category_name || null,
        commission_group_id: null,
        group_name: null,
        rule_source: 'staff_user',
        commission_type: 'Percentage',
        minimum_order_amount: 0.0,
        configured_value: staffCommissionPct,
        eligible_amount: lineAmount,
        commission_amount: earned,
      });
      continue;
    }

    ungroupedItemsTotal = round2(ungroupedItemsTotal + lineAmount);
  }

  // Tier 4: Business-level Sales Commission Configuration Fallback
  // Applies only to ungrouped items when no staff percentage is set (or order total when items were ungrouped/manual).
  let evaluatedFallbackType = null;
  let evaluatedFallbackPct = null;

  const fallbackEligible =
    itemRows.length > 0 ? ungroupedItemsTotal : (staffCommissionPct === null ? orderTotalBasis : 0);

  if (businessConfig && (fallbackEligible > 0 || ledgerEntries.length === 0)) {
    const meetsBizMin = orderTotalBasis >= businessConfig.minimum_order_amount;
    if (businessConfig.commission_type === 'Fixed') {
      evaluatedFallbackType = 'Fixed';
      const earned = meetsBizMin ? round2(businessConfig.fixed_commission_amount) : 0;
      if (earned > 0 || ledgerEntries.length === 0) {
        ledgerEntries.push({
          order_item_id: null,
          product_id: null,
          product_name: null,
          category_id: null,
          category_name: null,
          commission_group_id: null,
          group_name: null,
          rule_source: 'business_config',
          commission_type: 'Fixed',
          minimum_order_amount: businessConfig.minimum_order_amount,
          configured_value: businessConfig.fixed_commission_amount,
          eligible_amount: orderTotalBasis,
          commission_amount: earned,
        });
      }
    } else if (businessConfig.commission_type === 'Percentage') {
      evaluatedFallbackType = 'Percentage';
      evaluatedFallbackPct = businessConfig.commission_percentage;
      const basisAmt = ledgerEntries.length === 0 && itemRows.length === 0
        ? orderTotalBasis
        : fallbackEligible;
      const earned = meetsBizMin
        ? round2(basisAmt * (businessConfig.commission_percentage / 100))
        : 0;
      if (earned > 0 || ledgerEntries.length === 0) {
        ledgerEntries.push({
          order_item_id: null,
          product_id: null,
          product_name: null,
          category_id: null,
          category_name: null,
          commission_group_id: null,
          group_name: null,
          rule_source: 'business_config',
          commission_type: 'Percentage',
          minimum_order_amount: businessConfig.minimum_order_amount,
          configured_value: businessConfig.commission_percentage,
          eligible_amount: basisAmt,
          commission_amount: earned,
        });
      }
    }
  }

  // Persist ledger rows with immutable snapshots (only positive earnings or fallback threshold record)
  for (const entry of ledgerEntries) {
    if (entry.commission_amount <= 0 && entry.rule_source !== 'business_config') {
      continue;
    }
    await conn.execute(
      `INSERT INTO order_commissions
         (business_id, order_id, order_item_id, user_id, username,
          product_id, product_name, category_id, category_name,
          commission_group_id, group_name, rule_source, commission_type,
          minimum_order_amount, configured_value, eligible_amount, commission_amount)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        cleanBiz,
        numericOrderId,
        entry.order_item_id,
        resolvedUserId,
        resolvedUsername,
        entry.product_id,
        entry.product_name,
        entry.category_id,
        entry.category_name,
        entry.commission_group_id,
        entry.group_name,
        entry.rule_source,
        entry.commission_type,
        entry.minimum_order_amount,
        entry.configured_value,
        entry.eligible_amount,
        entry.commission_amount,
      ]
    );
  }

  // Compute order-level summary columns
  const totalCommissionAmount = round2(
    ledgerEntries.reduce((sum, e) => sum + Number(e.commission_amount || 0), 0)
  );
  const activeEntries = ledgerEntries.filter((e) => e.commission_amount > 0);
  let summaryType = null;
  let summaryPercentage = null;

  if (activeEntries.length > 0) {
    const distinctTypes = new Set(activeEntries.map((e) => e.commission_type));
    if (distinctTypes.size === 1) {
      const onlyType = activeEntries[0].commission_type;
      if (onlyType === 'Fixed') {
        summaryType = 'Fixed';
        summaryPercentage = null;
      } else {
        const distinctRates = new Set(activeEntries.map((e) => round2(e.configured_value)));
        if (distinctRates.size === 1) {
          summaryType = 'Percentage';
          summaryPercentage = round2(activeEntries[0].configured_value);
        } else {
          summaryType = 'Mixed';
          summaryPercentage = null;
        }
      }
    } else {
      summaryType = 'Mixed';
      summaryPercentage = null;
    }
  } else if (evaluatedFallbackType) {
    summaryType = evaluatedFallbackType;
    summaryPercentage = evaluatedFallbackType === 'Percentage' ? evaluatedFallbackPct : null;
  } else if (staffCommissionPct !== null) {
    summaryType = 'Percentage';
    summaryPercentage = staffCommissionPct;
  }

  await conn.execute(
    `UPDATE orders
        SET commission_type = ?,
            commission_percentage = ?,
            commission_amount = ?,
            commission_calculated_at = NOW()
      WHERE id = ? AND business_id = ?`,
    [summaryType, summaryPercentage, totalCommissionAmount, numericOrderId, cleanBiz]
  );

  return {
    calculated: true,
    order_id: numericOrderId,
    business_id: cleanBiz,
    user_id: resolvedUserId,
    commission_type: summaryType,
    commission_percentage: summaryPercentage,
    commission_amount: totalCommissionAmount,
  };
}

module.exports = {
  calculateAndPersistOrderCommission,
  loadActiveRulesForBusiness,
};
