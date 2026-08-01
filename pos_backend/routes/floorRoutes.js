const express = require('express');
const router = express.Router();
const { addFloor, getFloors, updateFloor, deleteFloor } = require('../controllers/floorController');

router.post('/', addFloor);
router.get('/', getFloors);
router.put('/:id', updateFloor);
router.delete('/:id', deleteFloor);

module.exports = router;
