const db = require('../config/db');

// POST /api/floors - Add Floor
async function addFloor(req, res) {
  try {
    const { name } = req.body;
    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Floor name is required.',
      });
    }

    const trimmedName = String(name).trim();

    // Check duplicate
    const [existing] = await db.execute(
      'SELECT id FROM floors WHERE LOWER(name) = LOWER(?)',
      [trimmedName]
    );

    if (existing.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Floor name already exists.',
      });
    }

    const [result] = await db.execute('INSERT INTO floors (name) VALUES (?)', [trimmedName]);

    const [newFloor] = await db.execute('SELECT * FROM floors WHERE id = ?', [result.insertId]);

    return res.status(201).json({
      success: true,
      message: 'Floor created successfully.',
      floor: newFloor[0],
    });
  } catch (error) {
    console.error('addFloor error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/floors - List Floors with Table Count
async function getFloors(req, res) {
  try {
    const [floors] = await db.execute(
      `SELECT f.*, COUNT(t.id) AS table_count 
       FROM floors f 
       LEFT JOIN tables t ON f.id = t.floor_id 
       GROUP BY f.id 
       ORDER BY f.id ASC`
    );

    return res.status(200).json({
      success: true,
      floors,
    });
  } catch (error) {
    console.error('getFloors error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// PUT /api/floors/:id - Edit Floor
async function updateFloor(req, res) {
  try {
    const { id } = req.params;
    const { name } = req.body;

    if (!name || String(name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Floor name is required.',
      });
    }

    const trimmedName = String(name).trim();

    const [duplicate] = await db.execute(
      'SELECT id FROM floors WHERE LOWER(name) = LOWER(?) AND id != ?',
      [trimmedName, id]
    );

    if (duplicate.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Floor name already exists.',
      });
    }

    await db.execute('UPDATE floors SET name = ? WHERE id = ?', [trimmedName, id]);

    const [updated] = await db.execute('SELECT * FROM floors WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: 'Floor updated successfully.',
      floor: updated[0],
    });
  } catch (error) {
    console.error('updateFloor error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// DELETE /api/floors/:id - Delete Floor
async function deleteFloor(req, res) {
  try {
    const { id } = req.params;

    const [existing] = await db.execute('SELECT id FROM floors WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Floor not found.',
      });
    }

    await db.execute('DELETE FROM floors WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: 'Floor deleted successfully.',
    });
  } catch (error) {
    console.error('deleteFloor error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

module.exports = {
  addFloor,
  getFloors,
  updateFloor,
  deleteFloor,
};
