const express = require('express');
const router = express.Router();
const {
  addTable,
  getTables,
  updateTable,
  updateTableStatus,
  deleteTable,
} = require('../controllers/tableController');

router.post('/', addTable);
router.get('/', getTables);
router.put('/:id', updateTable);
router.put('/:id/status', updateTableStatus);
router.delete('/:id', deleteTable);

module.exports = router;
