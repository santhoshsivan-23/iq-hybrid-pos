const express = require('express');
const router = express.Router();
const { getSettings, updateSetting, syncSettings } = require('../controllers/settingsController');

router.get('/', getSettings);
router.get('/sync', syncSettings);
router.post('/', updateSetting);

module.exports = router;
