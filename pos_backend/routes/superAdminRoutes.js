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

const {
  getAllEmailConfigs,
  getEmailConfig,
  saveEmailConfig,
  initiateOAuth,
  handleOAuthCallback,
  testEmailConfig,
} = require('../controllers/emailSenderController');

// Public routes
router.post('/register', registerSuperAdmin);
router.post('/login', loginSuperAdmin);

// OAuth routes (initiate and Google callback)
router.get('/email-settings/oauth/connect', initiateOAuth);
router.get('/email-settings/oauth/callback', handleOAuthCallback);

// Protected routes (Super Admin only)
router.get('/overview', requireSuperAdmin, getDashboardOverview);
router.get('/businesses', requireSuperAdmin, getBusinesses);
router.patch('/businesses/:id/status', requireSuperAdmin, updateBusinessStatus);
router.get('/email-settings', requireSuperAdmin, getAllEmailConfigs);
router.get('/email-settings/:business_id', requireSuperAdmin, getEmailConfig);
router.post('/email-settings', requireSuperAdmin, saveEmailConfig);
router.post('/email-settings/test', requireSuperAdmin, testEmailConfig);

module.exports = router;

