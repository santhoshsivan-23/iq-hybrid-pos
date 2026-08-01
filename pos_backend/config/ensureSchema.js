const db = require('./db');

/**
 * Add a column only when it is missing.
 *
 * `ADD COLUMN IF NOT EXISTS` is MariaDB-only syntax, so the column is looked
 * up in information_schema first — that works on MySQL and MariaDB alike.
 */
async function ensureColumn(table, column, definition) {
  const [rows] = await db.execute(
    `SELECT COUNT(*) AS cnt
       FROM information_schema.COLUMNS
      WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME   = ?
        AND COLUMN_NAME  = ?`,
    [table, column]
  );

  if ((rows[0] && rows[0].cnt) > 0) return false;

  await db.query(`ALTER TABLE \`${table}\` ADD COLUMN \`${column}\` ${definition}`);
  console.log(`🛠️  Added column ${table}.${column}`);
  return true;
}

/** Add an index only when it is missing. */
async function ensureIndex(table, indexName, columns) {
  const [rows] = await db.execute(
    `SELECT COUNT(*) AS cnt
       FROM information_schema.STATISTICS
      WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME   = ?
        AND INDEX_NAME   = ?`,
    [table, indexName]
  );

  if ((rows[0] && rows[0].cnt) > 0) return false;

  await db.query(`CREATE INDEX \`${indexName}\` ON \`${table}\` (${columns})`);
  console.log(`🛠️  Added index ${table}.${indexName}`);
  return true;
}

/**
 * Columns the dashboard depends on but that predate it.
 *
 * Runs once at startup so a freshly pulled checkout works without anyone
 * having to remember to run db/dashboard_schema.sql by hand.
 */
async function ensureDashboardSchema() {
  try {
    await ensureColumn('orders', 'customer_name', 'VARCHAR(150) NULL');
    await ensureColumn('orders', 'payment_method', "VARCHAR(50) NOT NULL DEFAULT 'Cash'");
    await ensureIndex('orders', 'idx_orders_created_at', 'created_at');
  } catch (error) {
    // A migration failure must not stop the API from booting — the dashboard
    // degrades to empty values, everything else keeps working.
    console.error('⚠️  ensureDashboardSchema failed:', error.message);
  }
}

module.exports = { ensureColumn, ensureIndex, ensureDashboardSchema };
