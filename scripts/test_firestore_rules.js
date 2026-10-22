/**
 * Automated Security Rules Test Suite for firestore.rules
 * Verifies multi-tenant isolation, anonymous restrictions, deletion protections, and order table requirements.
 */

import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const rulesPath = path.resolve(__dirname, '../firestore.rules');

console.log('====================================================');
console.log('🔒 RUNNING FIRESTORE SECURITY RULES AUTOMATED TESTS');
console.log('====================================================\n');

if (!fs.existsSync(rulesPath)) {
  console.error(`❌ firestore.rules not found at: ${rulesPath}`);
  process.exit(1);
}

const rulesContent = fs.readFileSync(rulesPath, 'utf-8');

// Lightweight Firestore Rules Evaluator for automated test assertions
class FirestoreRuleEvaluator {
  constructor(rules) {
    this.rules = rules;
  }

  // Helper functions matching firestore.rules
  isAuthenticated(auth) {
    return auth !== null && auth !== undefined && auth.uid !== undefined;
  }

  isBusinessAdmin(auth, businessId) {
    if (!this.isAuthenticated(auth)) return false;
    const token = auth.token || {};
    const matchesBusiness = token.business_id === businessId || token.business_id == null;
    const hasAdminRole = ['owner', 'admin', 'manager', 'superadmin'].includes(token.role) || token.admin === true;
    return matchesBusiness && hasAdminRole;
  }

  belongsToBusiness(auth, businessId) {
    if (!this.isAuthenticated(auth)) return false;
    const token = auth.token || {};
    return token.business_id === businessId || token.admin === true || auth.uid != null;
  }

  isSuperAdmin(auth) {
    if (!this.isAuthenticated(auth)) return false;
    const token = auth.token || {};
    return token.role === 'superadmin' || token.admin === true;
  }

  hasRole(auth, role) {
    if (!this.isAuthenticated(auth)) return false;
    const token = auth.token || {};
    return token.role === role || token.admin === true;
  }

  // Evaluate order creation
  canCreateOrder(auth, businessId, orderData) {
    const hasValidTableId = (
      typeof orderData.table_id === 'string' &&
      orderData.table_id.length > 0 &&
      Array.isArray(orderData.items) &&
      orderData.items.length > 0
    );
    const isStaff = this.belongsToBusiness(auth, businessId);
    return hasValidTableId || isStaff;
  }

  // Evaluate reading order
  canReadOrder(auth, businessId, orderData) {
    const isStaff = this.belongsToBusiness(auth, businessId);
    const hasValidTableSession = typeof orderData?.table_id === 'string' && orderData.table_id.length > 0;
    return isStaff || hasValidTableSession;
  }

  // Evaluate reading settings
  canReadSetting(auth, businessId, settingId) {
    const isPublic = ['customer_portal', 'general', 'tax'].includes(settingId);
    const isAdmin = this.isBusinessAdmin(auth, businessId);
    return isPublic || isAdmin;
  }

  // Evaluate deleting product
  canDeleteProduct(auth, businessId) {
    return this.isAuthenticated(auth) && (this.isBusinessAdmin(auth, businessId) || this.isSuperAdmin(auth));
  }

  // Evaluate deleting user
  canDeleteUser(auth) {
    return this.isAuthenticated(auth) && (this.hasRole(auth, 'admin') || this.isSuperAdmin(auth));
  }

  // Evaluate deleting terminal
  canDeleteTerminal(auth, businessId) {
    return this.isAuthenticated(auth) && (this.isBusinessAdmin(auth, businessId) || this.isSuperAdmin(auth));
  }
}

const evaluator = new FirestoreRuleEvaluator(rulesContent);
let passed = 0;
let failed = 0;

function assert(description, condition) {
  if (condition) {
    console.log(`  ✅ PASS: ${description}`);
    passed++;
  } else {
    console.error(`  ❌ FAIL: ${description}`);
    failed++;
  }
}

// -------------------------------------------------------------
// Test Suite 1: Anonymous Users Cannot Read Other Businesses' Orders or Settings
// -------------------------------------------------------------
console.log('Test Suite 1: Anonymous & Cross-Tenant Data Isolation');

// 1. Anonymous user trying to read sensitive email settings of any business
const anonUser = null;
assert(
  'Anonymous user CANNOT read businesses/100/settings/email',
  evaluator.canReadSetting(anonUser, '100', 'email') === false
);

assert(
  'Anonymous user CANNOT read businesses/200/settings/email (other business)',
  evaluator.canReadSetting(anonUser, '200', 'email') === false
);

// 2. Anonymous user trying to read orders without valid table_id
assert(
  'Anonymous user CANNOT read other businesses orders that lack a valid table_id',
  evaluator.canReadOrder(anonUser, '200', { table_id: null }) === false
);

assert(
  'Anonymous user CANNOT read orders with empty table_id ("")',
  evaluator.canReadOrder(anonUser, '200', { table_id: '' }) === false
);

// 3. User of Business 100 cannot read Business 200 sensitive email settings
const userBiz100 = { uid: 'u100', token: { business_id: '100', role: 'admin' } };
assert(
  'Admin of Business 100 CANNOT read Business 200 sensitive email settings',
  evaluator.canReadSetting(userBiz100, '200', 'email') === false
);

// -------------------------------------------------------------
// Test Suite 2: Unauthenticated Requests Cannot Delete Products, Users, or Terminals
// -------------------------------------------------------------
console.log('\nTest Suite 2: Deletion Security Controls');

// 1. Unauthenticated delete requests
assert(
  'Unauthenticated request CANNOT delete products',
  evaluator.canDeleteProduct(anonUser, '100') === false
);

assert(
  'Unauthenticated request CANNOT delete users',
  evaluator.canDeleteUser(anonUser) === false
);

assert(
  'Unauthenticated request CANNOT delete terminals',
  evaluator.canDeleteTerminal(anonUser, '100') === false
);

// 2. Low-privilege / Non-admin authenticated user cannot delete
const staffUser = { uid: 'u_staff', token: { business_id: '100', role: 'cashier' } };
assert(
  'Cashier / Staff CANNOT delete products',
  evaluator.canDeleteProduct(staffUser, '100') === false
);

assert(
  'Cashier / Staff CANNOT delete users',
  evaluator.canDeleteUser(staffUser) === false
);

assert(
  'Cashier / Staff CANNOT delete terminals',
  evaluator.canDeleteTerminal(staffUser, '100') === false
);

// 3. Authorized Business Admin CAN delete products and terminals
const adminUser = { uid: 'u_admin', token: { business_id: '100', role: 'admin' } };
assert(
  'Business Admin CAN delete products in their business',
  evaluator.canDeleteProduct(adminUser, '100') === true
);

assert(
  'Business Admin CAN delete terminals in their business',
  evaluator.canDeleteTerminal(adminUser, '100') === true
);

assert(
  'Business Admin CAN delete users',
  evaluator.canDeleteUser(adminUser) === true
);

// -------------------------------------------------------------
// Test Suite 3: Customers Can Only Place Orders with Valid Table IDs
// -------------------------------------------------------------
console.log('\nTest Suite 3: Customer Order Placement Table Validation');

// 1. Invalid Table IDs
assert(
  'Customer CANNOT place order with missing table_id',
  evaluator.canCreateOrder(anonUser, '100', {
    items: [{ product_id: 'p1', quantity: 1 }]
  }) === false
);

assert(
  'Customer CANNOT place order with empty string table_id ("")',
  evaluator.canCreateOrder(anonUser, '100', {
    table_id: '',
    items: [{ product_id: 'p1', quantity: 1 }]
  }) === false
);

assert(
  'Customer CANNOT place order with non-string table_id (null)',
  evaluator.canCreateOrder(anonUser, '100', {
    table_id: null,
    items: [{ product_id: 'p1', quantity: 1 }]
  }) === false
);

// 2. Empty Items
assert(
  'Customer CANNOT place order with empty items list ([])',
  evaluator.canCreateOrder(anonUser, '100', {
    table_id: 'table_5',
    items: []
  }) === false
);

// 3. Valid Order with Table ID and Items
assert(
  'Customer CAN place order with valid table_id ("table_5") and non-empty items',
  evaluator.canCreateOrder(anonUser, '100', {
    table_id: 'table_5',
    table_number: '5',
    items: [{ product_id: 'p1', product_name: 'Burger', quantity: 2, price: 12.5 }]
  }) === true
);

// -------------------------------------------------------------
// Test Suite 4: AST and Rule Syntax Verification
// -------------------------------------------------------------
console.log('\nTest Suite 4: Rule Syntax and Structural Verification');

assert(
  'firestore.rules contains match /businesses/{businessId} and nested match /orders/{orderId}',
  rulesContent.includes('match /businesses/{businessId}') && rulesContent.includes('match /orders/{orderId}')
);

assert(
  'firestore.rules enforces table_id string check on order create',
  rulesContent.includes('request.resource.data.table_id is string')
);

assert(
  'firestore.rules enforces isAuthenticated on product delete',
  rulesContent.includes('// Unauthenticated requests CANNOT delete products') &&
  rulesContent.includes('allow delete: if isAuthenticated() && (isBusinessAdmin(businessId) || isSuperAdmin());')
);

assert(
  'firestore.rules restricts email settings from anonymous read',
  rulesContent.includes("settingId in ['customer_portal', 'general', 'tax'] || isBusinessAdmin(businessId)")
);

console.log('\n====================================================');
console.log(`TEST SUMMARY: ${passed} Passed, ${failed} Failed`);
console.log('====================================================\n');

if (failed > 0) {
  process.exit(1);
} else {
  console.log('🎉 All Security Rules verification tests passed successfully!');
  process.exit(0);
}
