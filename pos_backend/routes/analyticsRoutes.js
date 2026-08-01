const express = require('express');
const router = express.Router();
const { getAnalyticsData, seedSampleData } = require('../controllers/analyticsController');

router.get('/', getAnalyticsData);
router.post('/seed', seedSampleData);

module.exports = router;
