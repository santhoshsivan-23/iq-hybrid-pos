const express = require('express');
const router = express.Router();
const {
  getSmartOrderProducts,
  searchSmartOrderProducts,
} = require('../controllers/smartOrderController');

// 20-products per load pagination endpoint
router.get('/products', getSmartOrderProducts);

// Product search endpoint
router.get('/products/search', searchSmartOrderProducts);

module.exports = router;
