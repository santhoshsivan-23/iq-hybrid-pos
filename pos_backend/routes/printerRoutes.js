const express = require('express');
const router = express.Router();
const {
  getPrinters,
  addPrinter,
  updatePrinter,
  deletePrinter,
  syncPrinters,
} = require('../controllers/printerController');

router.get('/', getPrinters);
router.post('/', addPrinter);
router.post('/sync', syncPrinters);
router.put('/:id', updatePrinter);
router.delete('/:id', deletePrinter);

module.exports = router;
