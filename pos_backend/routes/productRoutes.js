const express = require('express');
const router = express.Router();
const {
  addProduct,
  getProducts,
  getProductById,
  getProductByBarcode,
  updateProduct,
  updateStockStatus,
  adjustStock,
  deleteProduct,
} = require('../controllers/productController');

router.post('/', addProduct);
router.get('/', getProducts);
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
