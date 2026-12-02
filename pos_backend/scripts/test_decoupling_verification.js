/**
 * Verification test for users and businesses separation.
 * Tests DB integrity, auth, account/modules API, and superadmin APIs.
 */
const db = require('../config/db');
const { ensureMandatoryBusinessIdSchema } = require('../config/ensureSchema');
const { getDefaultBusinessId, validateBusinessId } = require('../utils/businessValidator');
const { findLicenseHolder } = require('../services/licenseService');

async function runTests() {
  console.log('--- STARTING USERS & BUSINESSES DECOUPLING VERIFICATION ---');

  // 1. Schema Check
  console.log('\n[TEST 1] Ensuring businesses base table...');
  await ensureMandatoryBusinessIdSchema();

  const [bizRows] = await db.query('SELECT * FROM businesses ORDER BY id ASC');
  console.log(`Found ${bizRows.length} rows in businesses table:`);
  for (const b of bizRows) {
    console.log(`  - Business ID: ${b.business_id}, Company: "${b.company_name}", Status: ${b.status}, Exp: ${b.expiration_date ? b.expiration_date.toISOString().split('T')[0] : 'null'}, DineIn: ${b.module_dine_in}, SmartOrder: ${b.module_smart_ordering}`);
  }
  if (bizRows.length === 0) {
    throw new Error('FAIL: businesses table is empty!');
  }
  console.log('PASSED: businesses table populated correctly.');

  // 2. Business Validator Helper
  console.log('\n[TEST 2] Testing businessValidator...');
  const defaultBiz = await getDefaultBusinessId();
  console.log(`Default Business ID resolved: "${defaultBiz}"`);
  if (!defaultBiz) {
    throw new Error('FAIL: getDefaultBusinessId returned empty string');
  }

  const valid988 = await validateBusinessId('988');
  console.log('validateBusinessId("988") result:', valid988);
  if (!valid988.valid) {
    throw new Error('FAIL: validateBusinessId("988") was invalid');
  }
  console.log('PASSED: businessValidator functions correctly with businesses table.');

  // 3. License Service Helper
  console.log('\n[TEST 3] Testing licenseService.findLicenseHolder...');
  const holder = await findLicenseHolder('988');
  console.log('findLicenseHolder("988") result:', {
    business_id: holder?.business_id,
    company_name: holder?.company_name,
    expiration_date: holder?.expiration_date,
    username: holder?.username,
  });
  if (!holder || holder.business_id !== '988') {
    throw new Error('FAIL: findLicenseHolder did not return business 988');
  }
  console.log('PASSED: licenseService successfully reads from businesses base table.');

  // 4. Test Super Admin Controller functions directly
  console.log('\n[TEST 4] Testing superAdminController functions...');
  const superAdminController = require('../controllers/superAdminController');

  // Mock res object
  const createMockRes = () => {
    const res = {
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
    };
    return res;
  };

  // Test getDashboardOverview
  const resOverview = createMockRes();
  await superAdminController.getDashboardOverview({}, resOverview);
  console.log('Overview response:', resOverview.jsonData);
  if (!resOverview.jsonData?.success || resOverview.jsonData?.overview?.total_businesses < 1) {
    throw new Error('FAIL: getDashboardOverview returned invalid data');
  }
  console.log('PASSED: getDashboardOverview uses businesses table.');

  // Test getBusinesses
  const resBusinesses = createMockRes();
  await superAdminController.getBusinesses({}, resBusinesses);
  console.log(`getBusinesses count: ${resBusinesses.jsonData?.count}`);
  const biz988InList = resBusinesses.jsonData?.businesses?.find(b => b.business_id === '988');
  console.log('Business 988 in list:', {
    business_id: biz988InList?.business_id,
    business_name: biz988InList?.business_name,
    status: biz988InList?.status,
    module_dine_in: biz988InList?.module_dine_in,
    module_smart_ordering: biz988InList?.module_smart_ordering,
  });
  if (!biz988InList) {
    throw new Error('FAIL: business 988 not found in getBusinesses');
  }
  console.log('PASSED: getBusinesses list fetched from businesses base table.');

  // Test getBusinessById
  const resById = createMockRes();
  await superAdminController.getBusinessById({ params: { id: '988' } }, resById);
  console.log('getBusinessById("988") result:', {
    business_id: resById.jsonData?.business?.business_id,
    company_name: resById.jsonData?.business?.company_name,
    total_orders: resById.jsonData?.business?.total_orders,
  });
  if (!resById.jsonData?.success) {
    throw new Error('FAIL: getBusinessById failed');
  }
  console.log('PASSED: getBusinessById successfully queried businesses base table.');

  // 5. Test Account Controller getBusinessModules
  console.log('\n[TEST 5] Testing accountController.getBusinessModules...');
  const accountController = require('../controllers/accountController');
  const resModules = createMockRes();
  await accountController.getBusinessModules({
    user: { business_id: '988' },
    query: {},
    headers: {},
  }, resModules);
  console.log('getBusinessModules("988") result:', {
    success: resModules.jsonData?.success,
    company_name: resModules.jsonData?.business?.company_name,
    super_admin_permissions: resModules.jsonData?.super_admin_permissions,
    customer_selections: resModules.jsonData?.customer_selections,
    effective_modules: resModules.jsonData?.effective_modules,
  });
  if (!resModules.jsonData?.success || !resModules.jsonData?.business) {
    throw new Error('FAIL: getBusinessModules failed');
  }
  console.log('PASSED: getBusinessModules returned full profile and permissions from businesses table.');

  console.log('\n--- ALL VERIFICATION TESTS PASSED SUCCESSFULLY! ---');
  process.exit(0);
}

runTests().catch((err) => {
  console.error('\nTEST FAILED WITH ERROR:', err);
  process.exit(1);
});
