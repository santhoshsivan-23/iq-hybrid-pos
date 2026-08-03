const express = require('express');
const router = express.Router();
const {
  addProduct,
  getProducts,
  getProductById,
  updateProduct,
  updateStockStatus,
  deleteProduct,
} = require('../controllers/productController');

router.post('/', addProduct);
router.get('/', getProducts);
router.get('/:id', getProductById);
router.put('/:id', updateProduct);
// Inline availability toggle from the Inventory list.
router.patch('/:id/stock-status', updateStockStatus);
router.delete('/:id', deleteProduct);

module.exports = router;
