const express = require('express');
const router  = express.Router();
const {
  createOrder,
  getOrders,
  getOrderStats,
  deleteCancelledOrders,
  getOrderById,
  updateOrderStatus,
} = require('../controllers/orderController');

router.post('/',                      createOrder);
router.get('/',                       getOrders);
router.get('/stats',                  getOrderStats);
router.delete('/cancelled',           deleteCancelledOrders);
router.get('/:id',                    getOrderById);
router.put('/:id/status',             updateOrderStatus);

module.exports = router;
