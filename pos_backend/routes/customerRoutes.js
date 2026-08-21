const express = require('express');
const router = express.Router();
const {
  getCustomerSettings,
  registerCustomer,
  loginCustomer,
  getCustomerMe,
  getAllCustomers,
  deleteCustomer,
} = require('../controllers/customerController');

// Customer Public / Session endpoints
router.get('/settings', getCustomerSettings);
router.post('/register', registerCustomer);
router.post('/login', loginCustomer);
router.get('/me', getCustomerMe);

// Admin / Management endpoints
router.get('/all', getAllCustomers);
router.delete('/:id', deleteCustomer);

module.exports = router;
