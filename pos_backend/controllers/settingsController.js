const db = require('../config/db');

// GET /api/settings
async function getSettings(req, res) {
  try {
    const [rows] = await db.execute('SELECT setting_key, setting_value FROM settings');

    const settingsObj = {};
    rows.forEach((row) => {
      settingsObj[row.setting_key] = row.setting_value;
    });

    return res.status(200).json({
      success: true,
      settings: settingsObj,
    });
  } catch (error) {
    console.error('getSettings error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

// POST /api/settings
async function updateSetting(req, res) {
  try {
    const { setting_key, setting_value } = req.body;

    if (!setting_key || setting_value === undefined) {
      return res.status(400).json({
        success: false,
        message: 'setting_key and setting_value are required.',
      });
    }

    const keyStr = String(setting_key).trim();
    const valStr = String(setting_value).trim();

    await db.execute(
      `INSERT INTO settings (setting_key, setting_value) 
       VALUES (?, ?) 
       ON DUPLICATE KEY UPDATE setting_value = ?`,
      [keyStr, valStr, valStr]
    );

    return res.status(200).json({
      success: true,
      message: 'Setting saved successfully.',
      key: keyStr,
      value: valStr,
    });
  } catch (error) {
    console.error('updateSetting error:', error);
    return res.status(500).json({
      success: false,
      message: 'Internal server error.',
    });
  }
}

module.exports = {
  getSettings,
  updateSetting,
};
