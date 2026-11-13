const express = require('express');
const router = express.Router();
const {
  addFloor,
  getFloors,
  updateFloor,
  deleteFloor,
  saveFloorPlanLayout,
} = require('../controllers/floorController');

router.post('/', addFloor);
router.get('/', getFloors);
router.put('/:id/floor-plan', saveFloorPlanLayout);
router.put('/:id', updateFloor);
router.delete('/:id', deleteFloor);

module.exports = router;
