const express = require('express');
const router = express.Router();
const {
  getAnalyticsData,
  seedSampleData,
  getProductAnalysis,
  getCategoryAnalysis,
} = require('../controllers/analyticsController');

router.get('/', getAnalyticsData);
router.get('/product-analysis', getProductAnalysis);
router.get('/category-analysis', getCategoryAnalysis);
router.post('/seed', seedSampleData);

module.exports = router;

