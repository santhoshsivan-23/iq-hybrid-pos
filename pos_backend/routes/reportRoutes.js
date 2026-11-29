const express = require('express');
const router = express.Router();
const { attachUser } = require('../middleware/attachUser');
const {
  getTodaysReport,
  getProductReport,
  getHourlyReport,
  getProductWithModifierReport,
} = require('../controllers/reportController');

router.use(attachUser);

router.get('/today', getTodaysReport);
router.get('/products', getProductReport);
router.get('/category', getProductReport);
router.get('/categories', getProductReport);
router.get('/hourly', getHourlyReport);
router.get('/product-modifiers', getProductWithModifierReport);
router.get('/product-with-modifiers', getProductWithModifierReport);

module.exports = router;

