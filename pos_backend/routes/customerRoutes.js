const express = require('express');
const router = express.Router();
const {
  getCustomerSettings,
  registerCustomer,
  loginCustomer,
  getCustomerMe,
  getAllCustomers,
  deleteCustomer,
  lookupCustomerByPhone,
  addCustomer,
} = require('../controllers/customerController');

// Customer Public / Session endpoints
router.get('/settings', getCustomerSettings);
router.post('/register', registerCustomer);
router.post('/login', loginCustomer);
router.get('/me', getCustomerMe);

// POS Fast Customer Lookup & Registration
router.get('/lookup', lookupCustomerByPhone);
router.get('/by-phone/:phone', lookupCustomerByPhone);
router.post('/add', addCustomer);

// Admin / Management endpoints
router.get('/all', getAllCustomers);
router.delete('/:id', deleteCustomer);

module.exports = router;
