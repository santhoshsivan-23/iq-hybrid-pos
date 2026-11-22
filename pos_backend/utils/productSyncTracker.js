const db = require('../config/db');

/**
 * Terminal-Based Product Synchronization Tracker.
 *
 * Uses the normalized `product_sync_tracking` table (one row per
 * `(business_id, product_id, terminal_id)`) as the source of truth for which
 * registered POS terminals have pending product changes (`created`, `updated`,
 * `deleted`) to synchronize incrementally into their local SQLite databases.
 *
 * Design guarantees:
 * - Multiple updates to the same product upsert cleanly without losing any
 *   pending terminal IDs (`ON DUPLICATE KEY UPDATE`).
 * - Incremental delta sync fetches ONLY the changed product IDs for the
 *   requesting terminal (`created`/`updated` → upsert; `deleted` → remove).
 * - Acknowledging sync for one terminal deletes ONLY that terminal's rows
 *   (and optionally only rows updated at/before the delta snapshot timestamp),
 *   never affecting any other terminal or concurrent newer updates.
 * - Once all terminals have acknowledged a product, zero rows remain for that
 *   product (automatic cleanup).
 */

const VALID_CHANGE_TYPES = ['created', 'updated', 'deleted'];

function parseTerminalId(raw) {
  if (raw === undefined || raw === null || raw === '') return null;
  const parsed = parseInt(raw, 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : null;
}

function normalizeChangeType(value) {
  return VALID_CHANGE_TYPES.includes(value) ? value : 'updated';
}

/**
 * Resolve business_id from explicit value, authenticated user, or by looking
 * up the terminal record in `terminals`.
 */
async function resolveBusinessIdForTerminal(terminalId, explicitBusinessId, runner = db) {
  if (explicitBusinessId && String(explicitBusinessId).trim() !== '') {
    return String(explicitBusinessId).trim();
  }
  const tid = parseTerminalId(terminalId);
  if (tid) {
    try {
      const [rows] = await runner.execute(
        'SELECT business_id FROM terminals WHERE id = ? LIMIT 1',
        [tid]
      );
      if (rows.length > 0 && rows[0].business_id) {
        return String(rows[0].business_id).trim();
      }
    } catch (_) {}
  }
  try {
    const [bizRows] = await runner.execute(
      "SELECT business_id FROM terminals WHERE (status = 'Active' OR status IS NULL) AND business_id IS NOT NULL AND TRIM(business_id) != '' LIMIT 1"
    );
    if (bizRows.length > 0 && bizRows[0].business_id) {
      return String(bizRows[0].business_id).trim();
    }
  } catch (_) {}
  return null;
}

/**
 * Mark a product as having pending changes for registered Active terminals
 * of a business. Called whenever a product is created, updated, stock-adjusted,
 * stock-status-toggled, or deleted from either the Admin Panel or Primary POS.
 *
 * When [excludeTerminalId] is provided (e.g., changes originating from the
 * Primary POS), that terminal's ID is NOT inserted into `product_sync_tracking`
 * while all other active terminals (Sub-Terminals) are marked pending.
 */
async function markProductUpdatedForAllTerminals(
  productId,
  businessId = null,
  changeType = 'updated',
  { excludeTerminalId = null } = {}
) {
  const pid = parseInt(productId, 10);
  if (!Number.isFinite(pid) || pid <= 0) return { terminalIds: [], businessId: null };

  const explicitBizId =
    businessId !== undefined && businessId !== null && String(businessId).trim() !== ''
      ? String(businessId).trim()
      : null;
  const cType = normalizeChangeType(changeType);
  const excludeTid = parseTerminalId(excludeTerminalId);
  let conn;
  try {
    conn = await db.getConnection();
    await conn.beginTransaction();

    // Resolve the authoritative business_id:
    // 1. Explicit business_id (from JWT / caller) if provided.
    // 2. Product's own business_id from `products` table if product exists.
    // 3. Originating terminal's business_id from `terminals` (Primary POS edits).
    let bId = explicitBizId;
    if (!bId && pid) {
      try {
        const [prodRows] = await conn.execute(
          'SELECT business_id FROM products WHERE id = ? LIMIT 1',
          [pid]
        );
        if (prodRows.length > 0 && prodRows[0].business_id) {
          bId = String(prodRows[0].business_id).trim();
        }
      } catch (_) {}
    }
    if (!bId) {
      bId = await resolveBusinessIdForTerminal(excludeTid, explicitBizId, conn);
    }

    const fetchActiveTerminals = async (targetBizId) => {
      if (!targetBizId) return [];
      const termSql = excludeTid
        ? `SELECT id
             FROM terminals
            WHERE business_id = ?
              AND (status = 'Active' OR status IS NULL)
              AND id <> ?`
        : `SELECT id
             FROM terminals
            WHERE business_id = ?
              AND (status = 'Active' OR status IS NULL)`;
      const termParams = excludeTid ? [targetBizId, excludeTid] : [targetBizId];
      const [rows] = await conn.execute(termSql, termParams);
      return rows;
    };

    let terminals = bId ? await fetchActiveTerminals(bId) : [];

    // If no explicit business_id and no originating terminal were supplied,
    // fall back to the single active business present in `terminals`.
    if (terminals.length === 0 && !explicitBizId && !excludeTid) {
      const [bizRows] = await conn.execute(
        `SELECT DISTINCT business_id
           FROM terminals
          WHERE (status = 'Active' OR status IS NULL)
            AND business_id IS NOT NULL
            AND TRIM(business_id) <> ''`
      );
      if (bizRows.length === 1 && bizRows[0].business_id) {
        bId = String(bizRows[0].business_id).trim();
        terminals = await fetchActiveTerminals(bId);
      }
    }

    const terminalIds = terminals
      .map((t) => parseInt(t.id, 10))
      .filter((id) => Number.isFinite(id) && id > 0);

    if (terminalIds.length > 0 && bId) {
      const placeholders = terminalIds.map(() => '(?, ?, ?, ?, ?)').join(', ');
      const values = [];
      for (const tid of terminalIds) {
        values.push(bId, pid, tid, cType, 'pending');
      }

      await conn.execute(
        `INSERT INTO product_sync_tracking (business_id, product_id, terminal_id, change_type, sync_status)
         VALUES ${placeholders}
         ON DUPLICATE KEY UPDATE
           change_type = VALUES(change_type),
           sync_status = 'pending',
           updated_at  = CURRENT_TIMESTAMP`,
        values
      );
    }

    await conn.commit();
    return {
      terminalIds,
      excludedTerminalId: excludeTid,
      businessId: bId,
      changeType: cType,
    };
  } catch (error) {
    if (conn) {
      try {
        await conn.rollback();
      } catch (_) {}
    }
    console.error('⚠️  markProductUpdatedForAllTerminals failed:', error.message);
    return { terminalIds: [], businessId: explicitBizId || null, error: error.message };
  } finally {
    if (conn) conn.release();
  }
}

/**
 * Check whether a specific terminal or business has any pending product updates.
 */
async function getPendingSyncForTerminal(terminalId, businessId = null, runner = db) {
  const tid = parseTerminalId(terminalId);
  const bId = await resolveBusinessIdForTerminal(tid, businessId, runner);
  if (!bId) {
    return {
      terminal_id: tid,
      business_id: null,
      sync_required: false,
      pending_count: 0,
      pending_product_ids: [],
    };
  }

  try {
    let rows;
    if (tid) {
      const [r] = await runner.execute(
        `SELECT product_id, change_type
           FROM product_sync_tracking
          WHERE business_id = ?
            AND terminal_id = ?
            AND sync_status = 'pending'
          ORDER BY updated_at DESC, product_id ASC`,
        [bId, tid]
      );
      rows = r;
    } else {
      const [r] = await runner.execute(
        `SELECT DISTINCT product_id, change_type
           FROM product_sync_tracking
          WHERE business_id = ?
            AND sync_status = 'pending'
          ORDER BY updated_at DESC, product_id ASC`,
        [bId]
      );
      rows = r;
    }

    const productIds = rows
      .map((r) => parseInt(r.product_id, 10))
      .filter((id) => Number.isFinite(id) && id > 0);

    return {
      terminal_id: tid,
      business_id: bId,
      sync_required: productIds.length > 0,
      pending_count: productIds.length,
      pending_product_ids: productIds,
    };
  } catch (error) {
    console.error('⚠️  getPendingSyncForTerminal failed:', error.message);
    return {
      terminal_id: tid,
      business_id: bId,
      sync_required: false,
      pending_count: 0,
      pending_product_ids: [],
    };
  }
}

/**
 * Return the pending incremental delta (upsert IDs vs deleted IDs + server
 * snapshot timestamp) for one terminal or business.
 */
async function getPendingDeltaForTerminal(terminalId, businessId = null, runner = db) {
  const tid = parseTerminalId(terminalId);
  const bId = await resolveBusinessIdForTerminal(tid, businessId, runner);
  if (!bId) {
    return {
      terminal_id: tid,
      business_id: null,
      server_time: null,
      upsert_product_ids: [],
      deleted_product_ids: [],
      all_product_ids: [],
    };
  }

  const [timeRows] = await runner.execute(
    "SELECT DATE_FORMAT(NOW(), '%Y-%m-%d %H:%i:%s') AS server_time"
  );
  const serverTime = timeRows[0]?.server_time || null;

  let rows;
  if (tid) {
    const [r] = await runner.execute(
      `SELECT product_id, change_type
         FROM product_sync_tracking
        WHERE business_id = ?
          AND terminal_id = ?
          AND sync_status = 'pending'
        ORDER BY updated_at ASC, product_id ASC`,
      [bId, tid]
    );
    rows = r;
  } else {
    const [r] = await runner.execute(
      `SELECT DISTINCT product_id, change_type
         FROM product_sync_tracking
        WHERE business_id = ?
          AND sync_status = 'pending'
        ORDER BY updated_at ASC, product_id ASC`,
      [bId]
    );
    rows = r;
  }

  const upsertIds = [];
  const deletedIds = [];
  const allIds = [];

  for (const row of rows) {
    const pid = parseInt(row.product_id, 10);
    if (!Number.isFinite(pid) || pid <= 0) continue;
    allIds.push(pid);
    if (row.change_type === 'deleted') {
      deletedIds.push(pid);
    } else {
      upsertIds.push(pid);
    }
  }

  return {
    terminal_id: tid,
    business_id: bId,
    server_time: serverTime,
    upsert_product_ids: upsertIds,
    deleted_product_ids: deletedIds,
    all_product_ids: allIds,
  };
}

/**
 * Remove pending rows from `product_sync_tracking` after
 * the client confirms both the Product API fetch AND its local SQLite update
 * succeeded. Other terminals' pending rows (and any newer updates arriving
 * after `syncedBefore`) remain untouched.
 */
async function acknowledgeTerminalSync(
  terminalId,
  businessId = null,
  { productIds = null, syncedBefore = null } = {}
) {
  const tid = parseTerminalId(terminalId);

  let conn;
  try {
    conn = await db.getConnection();
    await conn.beginTransaction();

    const bId = await resolveBusinessIdForTerminal(tid, businessId, conn);
    if (!bId) {
      await conn.rollback();
      return { success: false, message: 'Valid terminal_id or business_id is required.', cleared_count: 0 };
    }

    const clauses = ['business_id = ?'];
    const params = [bId];
    if (tid) {
      clauses.push('terminal_id = ?');
      params.push(tid);
    }

    if (Array.isArray(productIds) && productIds.length > 0) {
      const cleanIds = productIds
        .map((id) => parseInt(id, 10))
        .filter((id) => Number.isFinite(id) && id > 0);
      if (cleanIds.length === 0) {
        await conn.commit();
        return { success: true, terminal_id: tid, business_id: bId, cleared_count: 0 };
      }
      clauses.push(`product_id IN (${cleanIds.map(() => '?').join(', ')})`);
      params.push(...cleanIds);
    }

    if (syncedBefore && String(syncedBefore).trim() !== '') {
      clauses.push('updated_at <= ?');
      params.push(String(syncedBefore).trim());
    }

    const [result] = await conn.execute(
      `DELETE FROM product_sync_tracking WHERE ${clauses.join(' AND ')}`,
      params
    );

    await conn.commit();
    return {
      success: true,
      terminal_id: tid,
      business_id: bId,
      cleared_count: result?.affectedRows || 0,
    };
  } catch (error) {
    if (conn) {
      try {
        await conn.rollback();
      } catch (_) {}
    }
    console.error('⚠️  acknowledgeTerminalSync failed:', error.message);
    return { success: false, message: error.message, cleared_count: 0 };
  } finally {
    if (conn) conn.release();
  }
}

/**
 * Clean up tracking rows when a terminal is deleted from the Admin Panel.
 * Accepts an optional transaction connection [runner]. Since `terminals.id`
 * is globally unique, deletes all rows for that terminal_id.
 */
async function cleanupDeletedTerminal(terminalId, businessId = null, runner = db) {
  const tid = parseTerminalId(terminalId);
  if (!tid) return 0;
  try {
    const [result] = await runner.execute(
      'DELETE FROM product_sync_tracking WHERE terminal_id = ?',
      [tid]
    );
    return result?.affectedRows || 0;
  } catch (error) {
    console.error('⚠️  cleanupDeletedTerminal failed:', error.message);
    if (runner !== db) throw error;
    return 0;
  }
}

module.exports = {
  parseTerminalId,
  resolveBusinessIdForTerminal,
  markProductUpdatedForAllTerminals,
  getPendingSyncForTerminal,
  getPendingDeltaForTerminal,
  acknowledgeTerminalSync,
  cleanupDeletedTerminal,
};
