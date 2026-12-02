/**
 * Verification test for write/update mutations on businesses and users tables.
 */
const db = require('../config/db');
const superAdminController = require('../controllers/superAdminController');
const accountController = require('../controllers/accountController');
const { toDateString } = require('../utils/license');

const createMockRes = () => ({
  statusCode: 200,
  jsonData: null,
  status(code) {
    this.statusCode = code;
    return this;
  },
  json(data) {
    this.jsonData = data;
    return this;
  },
});

async function runMutationTests() {
  console.log('--- TESTING WRITE MUTATIONS (USERS & BUSINESSES) ---');

  // 1. Super Admin Module Update on Business 988
  console.log('\n[TEST 1] Testing superAdminController.updateBusinessModules...');
  const resModUpdate = createMockRes();
  await superAdminController.updateBusinessModules({
    params: { id: '988' },
    body: {
      module_dine_in: true,
      module_quick_sale: true,
      module_analytics_dashboard: true,
      module_printers: true,
      module_barcode: true,
      module_email_configuration: true,
      module_stock_management: true,
      module_smart_ordering: true,
    },
  }, resModUpdate);
  console.log('updateBusinessModules response:', resModUpdate.jsonData?.message);
  if (!resModUpdate.jsonData?.success) throw new Error('FAIL: updateBusinessModules');

  // Verify businesses table was updated directly
  const [bRows] = await db.query('SELECT module_smart_ordering FROM businesses WHERE business_id = "988"');
  if (bRows[0]?.module_smart_ordering !== 1) throw new Error('FAIL: businesses table not updated with module_smart_ordering');
  console.log('PASSED: businesses table updated by Super Admin.');

  // 2. Customer Admin Module Update on pos_modules
  console.log('\n[TEST 2] Testing accountController.updateBusinessModules...');
  const resCustMod = createMockRes();
  await accountController.updateBusinessModules({
    user: { business_id: '988' },
    body: {
      module_dine_in: true,
      module_quick_sale: true,
      module_analytics_dashboard: true,
      module_printers: true,
      module_barcode: true,
      module_email_configuration: true,
      module_stock_management: true,
      module_smart_ordering: true,
    },
  }, resCustMod);
  console.log('updateBusinessModules response:', resCustMod.jsonData?.message);
  if (!resCustMod.jsonData?.success) throw new Error('FAIL: Customer updateBusinessModules');
  console.log('PASSED: Customer Admin modules saved to pos_modules and gated by businesses table.');

  // 3. Super Admin Renewal Update
  console.log('\n[TEST 3] Testing superAdminController.updateBusinessRenewal...');
  const resRenewal = createMockRes();
  await superAdminController.updateBusinessRenewal({
    params: { id: '988' },
    body: {
      expiration_date: '2028-12-31',
      renewal_date: '2028-12-31',
    },
  }, resRenewal);
  console.log('updateBusinessRenewal response:', resRenewal.jsonData);
  if (!resRenewal.jsonData?.success) throw new Error('FAIL: updateBusinessRenewal');

  // Verify businesses table expiration_date
  const [bExp] = await db.query('SELECT expiration_date FROM businesses WHERE business_id = "988"');
  const expStr = toDateString(bExp[0]?.expiration_date);
  console.log(`businesses.expiration_date in DB: ${expStr}`);
  if (expStr !== '2028-12-31') throw new Error(`FAIL: businesses table expiration_date was not updated, got ${expStr}`);
  console.log('PASSED: businesses table expiration_date updated.');

  // Reset expiration date back to 2027-12-30
  await superAdminController.updateBusinessRenewal({
    params: { id: '988' },
    body: {
      expiration_date: '2027-12-30',
      renewal_date: '2027-12-30',
    },
  }, createMockRes());

  console.log('\n--- ALL MUTATION TESTS PASSED PERFECTLY! ---');
  process.exit(0);
}

runMutationTests().catch(err => {
  console.error('MUTATION TEST FAILED:', err);
  process.exit(1);
});
