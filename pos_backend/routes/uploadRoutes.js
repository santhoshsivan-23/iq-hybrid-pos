const express = require('express');
const router = express.Router();
const { upload, handleUpload } = require('../controllers/uploadController');

router.post('/', upload.single('image'), handleUpload);

module.exports = router;
