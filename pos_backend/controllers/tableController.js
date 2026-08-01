const db = require('../config/db');

// POST /api/tables - Add Table
async function addTable(req, res) {
  try {
    const { floor_id, table_name, status = 'Available' } = req.body;

    if (!floor_id || isNaN(parseInt(floor_id, 10))) {
      return res.status(400).json({
        success: false,
        message: 'Valid floor_id is required.',
      });
    }

    if (!table_name || String(table_name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Table name/number is required.',
      });
    }

    const fid = parseInt(floor_id, 10);
    const name = String(table_name).trim();
    const tableStatus = status === 'Reserved' ? 'Reserved' : 'Available';

    // Verify floor exists
    const [floor] = await db.execute('SELECT id FROM floors WHERE id = ?', [fid]);
    if (floor.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Floor not found.',
      });
    }

    const [result] = await db.execute(
      'INSERT INTO tables (floor_id, table_name, status) VALUES (?, ?, ?)',
      [fid, name, tableStatus]
    );

    const [newTable] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ?`,
      [result.insertId]
    );

    return res.status(201).json({
      success: true,
      message: 'Table created successfully.',
      table: newTable[0],
    });
  } catch (error) {
    console.error('addTable error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// GET /api/tables - Get Tables (Filter by floor_id optional)
async function getTables(req, res) {
  try {
    const { floor_id } = req.query;

    let sql = `
      SELECT t.*, f.name AS floor_name 
      FROM tables t 
      JOIN floors f ON t.floor_id = f.id
    `;
    const params = [];

    if (floor_id && !isNaN(parseInt(floor_id, 10))) {
      sql += ' WHERE t.floor_id = ?';
      params.push(parseInt(floor_id, 10));
    }

    sql += ' ORDER BY t.id ASC';

    const [tables] = await db.execute(sql, params);

    return res.status(200).json({
      success: true,
      tables,
    });
  } catch (error) {
    console.error('getTables error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// PUT /api/tables/:id - Edit Table details
async function updateTable(req, res) {
  try {
    const { id } = req.params;
    const { floor_id, table_name } = req.body;

    if (!table_name || String(table_name).trim() === '') {
      return res.status(400).json({
        success: false,
        message: 'Table name/number is required.',
      });
    }

    const name = String(table_name).trim();

    const [existing] = await db.execute('SELECT id FROM tables WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found.',
      });
    }

    if (floor_id) {
      await db.execute('UPDATE tables SET floor_id = ?, table_name = ? WHERE id = ?', [
        parseInt(floor_id, 10),
        name,
        id,
      ]);
    } else {
      await db.execute('UPDATE tables SET table_name = ? WHERE id = ?', [name, id]);
    }

    const [updated] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ?`,
      [id]
    );

    return res.status(200).json({
      success: true,
      message: 'Table updated successfully.',
      table: updated[0],
    });
  } catch (error) {
    console.error('updateTable error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// PUT /api/tables/:id/status - Toggle/Set Table Status ('Available' | 'Reserved')
async function updateTableStatus(req, res) {
  try {
    const { id } = req.params;
    const { status } = req.body;

    if (!status || !['Available', 'Reserved'].includes(status)) {
      return res.status(400).json({
        success: false,
        message: 'Valid status (Available or Reserved) is required.',
      });
    }

    const [existing] = await db.execute('SELECT id FROM tables WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found.',
      });
    }

    await db.execute('UPDATE tables SET status = ? WHERE id = ?', [status, id]);

    const [updated] = await db.execute(
      `SELECT t.*, f.name AS floor_name 
       FROM tables t 
       JOIN floors f ON t.floor_id = f.id 
       WHERE t.id = ?`,
      [id]
    );

    return res.status(200).json({
      success: true,
      message: `Table status updated to ${status}.`,
      table: updated[0],
    });
  } catch (error) {
    console.error('updateTableStatus error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// DELETE /api/tables/:id - Delete Table
async function deleteTable(req, res) {
  try {
    const { id } = req.params;

    const [existing] = await db.execute('SELECT id FROM tables WHERE id = ?', [id]);
    if (existing.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Table not found.',
      });
    }

    await db.execute('DELETE FROM tables WHERE id = ?', [id]);

    return res.status(200).json({
      success: true,
      message: 'Table deleted successfully.',
    });
  } catch (error) {
    console.error('deleteTable error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

module.exports = {
  addTable,
  getTables,
  updateTable,
  updateTableStatus,
  deleteTable,
};
