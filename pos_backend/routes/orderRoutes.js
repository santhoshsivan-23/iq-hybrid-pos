const express = require('express');
const router  = express.Router();
const { attachUser } = require('../middleware/attachUser');
const {
  createOrder,
  getOrders,
  getOrderStats,
  deleteCancelledOrders,
  getOrderById,
  updateOrderStatus,
  claimKitchenPrint,
} = require('../controllers/orderController');

// Optional, not required: these routes have always accepted anonymous calls and
// some POS screens still make them. When a token is present the order records
// who placed it; when it is not, the order still saves.
router.use(attachUser);

router.post('/',                      createOrder);
router.get('/',                       getOrders);
router.get('/stats',                  getOrderStats);
router.delete('/cancelled',           deleteCancelledOrders);
router.get('/:id',                    getOrderById);
router.put('/:id/status',             updateOrderStatus);
router.post('/:id/kitchen-print',     claimKitchenPrint);

module.exports = router;
