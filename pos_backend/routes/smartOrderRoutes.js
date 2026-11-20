const express = require('express');
const router = express.Router();
const { attachUser } = require('../middleware/attachUser');
const {
  getSmartOrderProducts,
  searchSmartOrderProducts,
  getSmartOrderQR,
  getSmartOrderCartConfig,
} = require('../controllers/smartOrderController');
const {
  upload,
  handleUploadError,
  getDisplayAssets,
  getAllImages,
  uploadImage,
  toggleImageStatus,
  updateImageDetails,
  deleteImage,
  getConfig,
  saveConfig,
} = require('../controllers/smartOrderImageController');

// ── Public Customer & Landing Endpoints ───────────────
// 20-products per load pagination endpoint
router.get('/products', getSmartOrderProducts);

// Product search endpoint
router.get('/products/search', searchSmartOrderProducts);

// Smart Ordering QR code endpoint (Sign Up or Takeaway)
router.get('/qr', getSmartOrderQR);

// New Dedicated Cart Configuration endpoint: brings ONLY Round off, Payment Methods, and Tax
router.get('/cart-config', getSmartOrderCartConfig);

// Public Display Assets API for Customer Ordering Web App
// Returns active landing image, active logo, active banners, and headline config
router.get('/display-assets', getDisplayAssets);

// Public/Admin Headline configuration retrieval
router.get('/config', getConfig);

// ── Admin Asset & Configuration Management Endpoints ──
// Save Headline texts and colors
router.post('/config', attachUser, saveConfig);

// Retrieve all uploaded images (with optional ?type=landing|banner|logo filter)
router.get('/images', attachUser, getAllImages);

// Upload a new image (Landing Image, Banner Image, or Logo)
router.post('/images', attachUser, upload.single('image'), handleUploadError, uploadImage);

// Toggle or update active status of an image
router.patch('/images/:id/toggle', attachUser, toggleImageStatus);
router.put('/images/:id/status', attachUser, toggleImageStatus);

// Update image details (title, display order)
router.put('/images/:id', attachUser, updateImageDetails);

// Delete an image
router.delete('/images/:id', attachUser, deleteImage);

module.exports = router;
