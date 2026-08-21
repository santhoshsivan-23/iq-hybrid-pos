const express = require('express');
const router = express.Router();
const {
  addTable,
  getTables,
  getTableById,
  getTableQR,
  updateTable,
  updateTableStatus,
  deleteTable,
} = require('../controllers/tableController');

router.post('/', addTable);
router.get('/', getTables);
router.get('/:id', getTableById);
router.get('/:id/qr', getTableQR);
router.put('/:id', updateTable);
router.put('/:id/status', updateTableStatus);
router.delete('/:id', deleteTable);

module.exports = router;

