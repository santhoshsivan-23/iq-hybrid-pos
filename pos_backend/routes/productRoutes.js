const express = require('express');
const router = express.Router();
const { attachUser } = require('../middleware/attachUser');
const {
  addProduct,
  bulkAddProducts,
  getProducts,
  getProductById,
  getProductByBarcode,
  updateProduct,
  updateStockStatus,
  adjustStock,
  deleteProduct,
  getProductSyncStatus,
  getProductSyncDelta,
  acknowledgeProductSync,
} = require('../controllers/productController');

// Attach authenticated user (and business_id) when JWT is provided so
// product_sync_tracking scopes accurately to the caller's business.
router.use(attachUser);

router.post('/', addProduct);
router.post('/bulk', bulkAddProducts);
router.get('/', getProducts);

// Terminal-based product synchronization tracking routes (ahead of `/:id`).
router.get('/sync-status', getProductSyncStatus);
router.get('/sync-delta', getProductSyncDelta);
router.post('/sync-ack', acknowledgeProductSync);

// Registered ahead of `/:id` — Express matches in order, and a barcode is all
// digits, so `/barcode/8901234567890` would otherwise be read as id "barcode".
router.get('/barcode/:barcode', getProductByBarcode);
router.get('/:id', getProductById);
router.put('/:id', updateProduct);
// Inline availability toggle from the Inventory list.
router.patch('/:id/stock-status', updateStockStatus);
// Fast stock adjustment endpoint
router.patch('/:id/adjust-stock', adjustStock);
router.delete('/:id', deleteProduct);

module.exports = router;
