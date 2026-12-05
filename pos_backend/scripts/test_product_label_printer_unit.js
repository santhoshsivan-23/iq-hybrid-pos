/**
 * Offline unit & regression verification for Per-Product Label Printer Enable/Disable:
 *   1. schema / SQL definitions (ensureSchema.js + productController.js + orderController.js)
 *   2. productExcelService: empty default 'Label Printer' template column, "enable" -> 1,
 *      empty -> 0, invalid value rejection, failed rows export
 *   3. productController: single add, combo add, bulk add, update (toggle ON/OFF & omit preservation),
 *      getProducts(all=true) using an in-memory stubbed MySQL driver
 */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const XLSX = require('xlsx');

const backendRoot = path.resolve(__dirname, '..');

function runExcelTests() {
  const excel = require(path.join(backendRoot, 'services', 'productExcelService'));

  assert.equal(excel.TEMPLATE_COLUMNS[12], 'Label Printer');
  assert.equal(excel.ERROR_EXPORT_COLUMNS[12], 'Label Printer');
  assert.equal(excel.ERROR_EXPORT_COLUMNS[13], 'Error Message');

  // 1. Template download leaves Label Printer completely empty on all rows
  const tplBuf = excel.generateTemplateWorkbookBuffer(5);
  const wbTpl = XLSX.read(tplBuf, { type: 'buffer' });
  const aoaTpl = XLSX.utils.sheet_to_json(wbTpl.Sheets.Products, { header: 1, defval: '' });
  assert.equal(aoaTpl.length, 6);
  assert.deepEqual(aoaTpl[0], excel.TEMPLATE_COLUMNS);
  for (let r = 1; r <= 5; r += 1) {
    assert.equal(aoaTpl[r][6], 'disabled');
    assert.equal(aoaTpl[r][8], 'active');
    assert.equal(aoaTpl[r][9], 'instock');
    assert.equal(aoaTpl[r][12], '', `Row ${r} Label Printer column must start empty`);
  }

  // 2. Parsing & untouched template row detection
  const mixedWb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(
    mixedWb,
    XLSX.utils.aoa_to_sheet([
      excel.TEMPLATE_COLUMNS,
      ['Label ON Item', 100, '', '', 'SKU-L-ON', '', 'disabled', '', 'active', 'instock', '', '', 'enable'],
      ['Label ON Caps', 120, '', '', 'SKU-L-CAP', '', 'disabled', '', 'active', 'instock', '', '', ' ENABLE '],
      ['Label Empty Item', 80, '', '', 'SKU-L-OFF', '', 'disabled', '', 'active', 'instock', '', '', ''],
      ['Label Bad Value', 90, '', '', 'SKU-L-BAD', '', 'disabled', '', 'active', 'instock', '', '', 'yes'],
      // Untouched template row -> ignored cleanly
      ['', '', '', '', '', '', 'disabled', '', 'active', 'instock', '', '', ''],
    ]),
    'Products'
  );
  const mixedBuf = XLSX.write(mixedWb, { type: 'buffer', bookType: 'xlsx' });
  const parsed = excel.parseExcelBufferToRawRows(mixedBuf, 'test.xlsx');
  assert.equal(parsed.length, 4);
  assert.equal(parsed[0].label_printer, 'enable');
  assert.equal(parsed[2].label_printer, '');
  assert.equal(parsed[3].label_printer, 'yes');

  // 3. Validate rows against stubbed MySQL pool
  return (async () => {
    const db = require(path.join(backendRoot, 'config', 'db'));
    const origExecute = db.execute;
    db.execute = async (sql) => {
      if (sql.includes('FROM categories')) {
        return [[{ id: 1, name: 'General', title: 'General' }]];
      }
      if (sql.includes('FROM products WHERE sku IN')) {
        return [[]];
      }
      if (sql.includes('SELECT id, name, category_id FROM products')) {
        return [[]];
      }
      return [[]];
    };

    try {
      const validation = await excel.validateExcelRowsForBusiness({
        businessId: '100',
        rawRows: parsed,
      });

      assert.equal(validation.total_records, 4);
      assert.equal(validation.valid_records, 3);
      assert.equal(validation.invalid_records, 1);

      const rOn = validation.rows[0];
      assert.equal(rOn.validation_status, 'valid');
      assert.equal(rOn.label_printer_enabled, true);
      assert.equal(rOn.db_payload.label_printer_enabled, 1);

      const rCaps = validation.rows[1];
      assert.equal(rCaps.validation_status, 'valid');
      assert.equal(rCaps.label_printer_enabled, true);
      assert.equal(rCaps.db_payload.label_printer_enabled, 1);

      const rEmpty = validation.rows[2];
      assert.equal(rEmpty.validation_status, 'valid');
      assert.equal(rEmpty.label_printer_enabled, false);
      assert.equal(rEmpty.db_payload.label_printer_enabled, 0);

      const rBad = validation.rows[3];
      assert.equal(rBad.validation_status, 'invalid');
      assert.match(rBad.error_message, /Invalid Label Printer value "yes"/);

      // Export failed rows includes Label Printer column at index 12 & Error at index 13
      const failedBuf = excel.generateFailedRowsWorkbookBuffer([excel.toPublicPreviewRow(rBad)]);
      const failedWb = XLSX.read(failedBuf, { type: 'buffer' });
      const failedAoa = XLSX.utils.sheet_to_json(failedWb.Sheets['Failed Products'], { header: 1, defval: '' });
      assert.deepEqual(failedAoa[0], excel.ERROR_EXPORT_COLUMNS);
      assert.equal(failedAoa[1][12], 'yes');
      assert.match(failedAoa[1][13], /Invalid Label Printer value "yes"/);
    } finally {
      db.execute = origExecute;
    }
  })();
}

async function runControllerTests() {
  const db = require(path.join(backendRoot, 'config', 'db'));
  const productCtrl = require(path.join(backendRoot, 'controllers', 'productController'));

  const origExecute = db.execute;
  const origQuery = db.query;

  const storedProducts = new Map();
  let nextId = 500;

  db.execute = async (sql, params = []) => {
    if (sql.includes('SELECT id, name FROM products WHERE sku')) return [[]];
    if (sql.includes('SELECT id, name FROM products WHERE barcode')) return [[]];
    if (sql.startsWith('INSERT INTO products')) {
      const id = ++nextId;
      // params: businessId, name, subtitle, catId, sku, barcode, brand, price, stock, trackStockVal, labelPrinterVal, ...
      storedProducts.set(id, {
        id,
        business_id: params[0],
        name: params[1],
        subtitle: params[2],
        category_id: params[3],
        sku: params[4],
        barcode: params[5],
        brand: params[6],
        price: params[7],
        stock: params[8],
        track_stock: params[9],
        label_printer_enabled: params[10],
        status: params[11],
        stock_status: params[12],
        image_url: params[13],
        product_type: params[14],
        category_name: 'General',
      });
      return [{ insertId: id, affectedRows: 1 }];
    }
    if (sql.includes('INSERT INTO combo_items')) return [{ affectedRows: 1 }];
    if (sql.includes('DELETE FROM combo_items')) return [{ affectedRows: 1 }];
    if (sql.includes('FROM combo_items')) return [[]];
    if (sql.includes('FROM products WHERE id = ?')) {
      const row = storedProducts.get(Number(params[0]));
      return [row ? [row] : []];
    }
    if (sql.includes('FROM products p') && sql.includes('WHERE p.id = ?')) {
      const row = storedProducts.get(Number(params[0]));
      return [row ? [{ ...row }] : []];
    }
    if (sql.includes('UPDATE products')) {
      const id = Number(params[params.length - 1]);
      const row = storedProducts.get(id);
      if (row) {
        row.name = params[0];
        row.price = params[6];
        row.stock = params[7];
        row.track_stock = params[8];
        row.label_printer_enabled = params[9];
        row.product_type = params[13];
      }
      return [{ affectedRows: 1 }];
    }
    if (sql.includes('SELECT p.id, p.business_id, p.name') && sql.includes('FROM products p')) {
      return [Array.from(storedProducts.values())];
    }
    if (sql.includes('SHOW COLUMNS') || sql.includes('SHOW INDEX') || sql.includes('CREATE TABLE') || sql.includes('INSERT INTO product_sync_tracking')) {
      return [[]];
    }
    if (sql.includes('SELECT id FROM terminals')) return [[]];
    if (sql.includes('SELECT business_id FROM')) return [[{ business_id: '100' }]];
    return [[]];
  };
  db.query = async () => [[]];

  const makeRes = () => ({
    statusCode: 200,
    body: null,
    status(c) { this.statusCode = c; return this; },
    json(b) { this.body = b; return this; },
  });

  try {
    // 1. Single Add defaults to 0 / false
    const resAddDefault = makeRes();
    await productCtrl.addProduct(
      { businessId: '100', headers: {}, query: {}, body: { name: 'Plain Tea', price: 20 } },
      resAddDefault
    );
    assert.equal(resAddDefault.statusCode, 201);
    assert.equal(resAddDefault.body.product.label_printer_enabled, false);
    assert.equal(storedProducts.get(resAddDefault.body.product.id).label_printer_enabled, 0);

    // 2. Single Add with label_printer_enabled: 1 -> saved as 1 / true
    const resAddEnabled = makeRes();
    await productCtrl.addProduct(
      { businessId: '100', headers: {}, query: {}, body: { name: 'Iced Coffee', price: 90, label_printer_enabled: 1 } },
      resAddEnabled
    );
    assert.equal(resAddEnabled.statusCode, 201);
    assert.equal(resAddEnabled.body.product.label_printer_enabled, true);
    assert.equal(storedProducts.get(resAddEnabled.body.product.id).label_printer_enabled, 1);

    // 3. Edit Product: omitting label_printer_enabled preserves 1; passing 0 disables it
    const editKeepRes = makeRes();
    await productCtrl.updateProduct(
      {
        params: { id: resAddEnabled.body.product.id },
        businessId: '100',
        headers: {},
        query: {},
        body: { name: 'Iced Coffee XL', price: 110 },
      },
      editKeepRes
    );
    assert.equal(editKeepRes.statusCode, 200);
    assert.equal(editKeepRes.body.product.label_printer_enabled, true);

    const editDisableRes = makeRes();
    await productCtrl.updateProduct(
      {
        params: { id: resAddEnabled.body.product.id },
        businessId: '100',
        headers: {},
        query: {},
        body: { name: 'Iced Coffee XL', price: 110, label_printer_enabled: 0 },
      },
      editDisableRes
    );
    assert.equal(editDisableRes.statusCode, 200);
    assert.equal(editDisableRes.body.product.label_printer_enabled, false);
    assert.equal(storedProducts.get(resAddEnabled.body.product.id).label_printer_enabled, 0);

    // 4. Combo & Bulk Add support label_printer_enabled = 1 and default 0
    const bulkRes = makeRes();
    await productCtrl.bulkAddProducts(
      {
        businessId: '100',
        headers: {},
        query: {},
        body: {
          products: [
            { name: 'Bulk Default Off', price: 50 },
            {
              name: 'Combo Label On',
              price: 199,
              product_type: 'combo',
              combo_item_ids: [resAddDefault.body.product.id],
              label_printer_enabled: 'enable',
            },
          ],
        },
      },
      bulkRes
    );
    assert.equal(bulkRes.statusCode, 201);
    assert.equal(bulkRes.body.products[0].label_printer_enabled, false);
    assert.equal(bulkRes.body.products[1].label_printer_enabled, true);

    // 5. getProducts?all=true includes label_printer_enabled
    const allRes = makeRes();
    await productCtrl.getProducts(
      { businessId: '100', headers: {}, query: { all: 'true' } },
      allRes
    );
    assert.equal(allRes.statusCode, 200);
    const comboRow = allRes.body.products.find((p) => p.name === 'Combo Label On');
    assert.equal(comboRow.label_printer_enabled, true);
  } finally {
    db.execute = origExecute;
    db.query = origQuery;
  }
}

function runSchemaStaticChecks() {
  const ensureSchemaSrc = fs.readFileSync(path.join(backendRoot, 'config', 'ensureSchema.js'), 'utf8');
  assert(ensureSchemaSrc.includes("'label_printer_enabled'"), 'ensureSchema must alter products table');
  const orderCtrlSrc = fs.readFileSync(path.join(backendRoot, 'controllers', 'orderController.js'), 'utf8');
  assert(
    orderCtrlSrc.includes('COALESCE(p.label_printer_enabled, 0) AS label_printer_enabled'),
    'orderController must join p.label_printer_enabled for fallback'
  );
}

(async () => {
  runSchemaStaticChecks();
  await runExcelTests();
  await runControllerTests();
  console.log('✅ All backend label printer unit & Excel tests passed!');
})().catch((err) => {
  console.error('❌ Test failed:', err);
  process.exit(1);
});
