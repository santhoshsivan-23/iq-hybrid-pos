const express = require('express');
const router = express.Router();
const {
  getAccount,
  updateAccount,
  changePassword,
} = require('../controllers/accountController');
const { requireAuth } = require('../middleware/requireAuth');
const {
  validateAccountUpdate,
  validatePasswordChange,
} = require('../middleware/validateAccount');

// Every route here is authenticated — the account acted on is always the one
// in the token, never one named in the URL or body.
router.use(requireAuth);

// GET /api/account
router.get('/', getAccount);

// PUT /api/account
router.put('/', validateAccountUpdate, updateAccount);

// PUT /api/account/password
router.put('/password', validatePasswordChange, changePassword);

module.exports = router;
