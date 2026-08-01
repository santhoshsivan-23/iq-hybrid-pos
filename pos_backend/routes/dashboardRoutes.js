const express = require('express');
const router = express.Router();
const {
  getSummary,
  getSalesTrend,
  getTopProducts,
  getRecentOrders,
} = require('../controllers/dashboardController');

router.get('/summary',       getSummary);
router.get('/sales-trend',   getSalesTrend);
router.get('/top-products',  getTopProducts);
router.get('/recent-orders', getRecentOrders);

module.exports = router;
