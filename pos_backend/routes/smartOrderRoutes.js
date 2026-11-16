const express = require('express');
const router = express.Router();
const {
  getSmartOrderProducts,
  searchSmartOrderProducts,
  getSmartOrderQR,
} = require('../controllers/smartOrderController');

// 20-products per load pagination endpoint
router.get('/products', getSmartOrderProducts);

// Product search endpoint
router.get('/products/search', searchSmartOrderProducts);

// Smart Ordering QR code endpoint (Sign Up or Takeaway)
router.get('/qr', getSmartOrderQR);

module.exports = router;
