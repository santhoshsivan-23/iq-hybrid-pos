const express = require('express');
const router = express.Router();
const {
  registerSuperAdmin,
  loginSuperAdmin,
  getDashboardOverview,
  getBusinesses,
  updateBusinessStatus,
} = require('../controllers/superAdminController');
const { requireSuperAdmin } = require('../middleware/superAdminMiddleware');

// Public routes
router.post('/register', registerSuperAdmin);
router.post('/login', loginSuperAdmin);

// Protected routes (Super Admin only)
router.get('/overview', requireSuperAdmin, getDashboardOverview);
router.get('/businesses', requireSuperAdmin, getBusinesses);
router.patch('/businesses/:id/status', requireSuperAdmin, updateBusinessStatus);

module.exports = router;
