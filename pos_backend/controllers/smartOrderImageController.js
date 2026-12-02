const multer = require('multer');
const path = require('path');
const fs = require('fs');
const db = require('../config/db');
const { resolveBusinessIdFromReq } = require('../utils/businessValidator');
const {
  QR_ORDER_TYPE_KEY,
  normalizeQrOrderType,
  saveBusinessQrOrderType,
} = require('../utils/qrOrderTypeHelper');

// Ensure uploads directory exists
const uploadDir = path.join(__dirname, '../uploads');
if (!fs.existsSync(uploadDir)) {
  fs.mkdirSync(uploadDir, { recursive: true });
}

// Multer Storage Configuration for Smart Ordering assets
const storage = multer.diskStorage({
  destination: function (req, file, cb) {
    cb(null, uploadDir);
  },
  filename: function (req, file, cb) {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1e9);
    const ext = path.extname(file.originalname) || '.png';
    cb(null, 'so-' + uniqueSuffix + ext);
  },
});

// Allowed MIME types for Smart Ordering assets (PNG, JPEG, WEBP, GIF, SVG)
const ALLOWED_MIME = [
  'image/png',
  'image/jpeg',
  'image/webp',
  'image/gif',
  'image/svg+xml',
];

const upload = multer({
  storage: storage,
  limits: { fileSize: 10 * 1024 * 1024 }, // 10MB limit
  fileFilter: function (req, file, cb) {
    if (ALLOWED_MIME.includes(file.mimetype)) {
      return cb(null, true);
    }
    cb(new Error('UNSUPPORTED_FILE_TYPE'));
  },
});

function handleUploadError(err, req, res, next) {
  if (!err) return next();

  if (err.message === 'UNSUPPORTED_FILE_TYPE') {
    return res.status(400).json({
      success: false,
      message: 'Only PNG, JPG, WEBP, GIF, and SVG images are supported.',
    });
  }

  if (err.code === 'LIMIT_FILE_SIZE') {
    return res.status(400).json({
      success: false,
      message: 'Image is larger than 10 MB. Please upload a smaller file.',
    });
  }

  console.error('smart-order upload error:', err);
  return res.status(500).json({
    success: false,
    message: 'Image upload failed.',
  });
}

/**
 * Normalizes input image type string into 'landing' | 'banner' | 'logo'
 */
function normalizeImageType(type) {
  if (!type || typeof type !== 'string') return null;
  const lower = type.trim().toLowerCase();
  if (lower === 'landing' || lower === 'landing image' || lower === 'landing_image') {
    return 'landing';
  }
  if (lower === 'banner' || lower === 'banner image' || lower === 'banner_image') {
    return 'banner';
  }
  if (lower === 'logo') {
    return 'logo';
  }
  return null;
}

/**
 * Validates hex color code format (#RGB, #RRGGBB, #RRGGBBAA)
 */
function isValidHexColor(color) {
  if (!color || typeof color !== 'string') return false;
  return /^#([A-Fa-f0-9]{3}|[A-Fa-f0-9]{6}|[A-Fa-f0-9]{8})$/.test(color.trim());
}

/**
 * Formats database row into client-friendly image object
 */
function formatImageRow(row, req) {
  if (!row) return null;
  const protocol = req ? (req.protocol || 'http') : 'http';
  const host = req ? (req.get('host') || 'localhost:5000') : 'localhost:5000';
  const rawUrl = row.image_url || '';
  const fullUrl =
    rawUrl.startsWith('http://') || rawUrl.startsWith('https://')
      ? rawUrl
      : `${protocol}://${host}${rawUrl.startsWith('/') ? '' : '/'}${rawUrl}`;

  return {
    id: Number(row.id),
    image_type: row.image_type,
    image_url: rawUrl,
    full_url: fullUrl,
    title: row.title || '',
    is_active: Boolean(row.is_active),
    display_order: Number(row.display_order || 0),
    created_at: row.created_at,
    updated_at: row.updated_at,
  };
}

/**
 * Helper to fetch current headline & color config (plus QR order type) from settings table
 */
async function fetchHeadlineConfig(businessId = null) {
  let sql = `SELECT setting_key, setting_value, order_type FROM settings 
     WHERE setting_key IN(
    'smart_order_heading_1',
    'smart_order_color_1',
    'smart_order_heading_2',
    'smart_order_color_2',
       'smart_order_product_layout',
    'qr_order_type'
  )`;
  const params = [];
  if (businessId) {
    sql += ' AND business_id = ?';
    params.push(businessId);
  }

  const [rows] = await db.query(sql, params);

  const map = {};
  let qrOrderType = 0; // Default: 0 = Dynamic QR
  for (const r of rows) {
    map[r.setting_key] = r.setting_value;
    if (r.setting_key === QR_ORDER_TYPE_KEY) {
      const rawOt = (r.order_type !== undefined && r.order_type !== null)
        ? r.order_type
        : r.setting_value;
      qrOrderType = normalizeQrOrderType(rawOt);
    }
  }

  return {
    heading_1: map['smart_order_heading_1'] || '',
    color_1: map['smart_order_color_1'] || '#111827',
    heading_2: map['smart_order_heading_2'] || '',
    color_2: map['smart_order_color_2'] || '#16a34a',
    product_layout: map['smart_order_product_layout'] === 'layout_2' ? 'layout_2' : 'layout_1',
    order_type: qrOrderType,
    qr_order_type: qrOrderType,
  };
}

/**
 * GET /api/smart-order/display-assets
 * Public API for Customer Ordering Web App to retrieve active images and headline config.
 * - Active Landing Image (single)
 * - Active Logo (single)
 * - Active Banner Images (multiple, sorted by display_order ASC)
 * - Config (heading 1 & 2 texts and colors)
 */
async function getDisplayAssets(req, res) {
  try {
    const { type } = req.query;
    const requestedType = type ? normalizeImageType(type) : null;
    const rawBiz = resolveBusinessIdFromReq(req);
    const bizId = rawBiz ? String(rawBiz).trim() : null;

    // 1. Fetch active Landing Image (scoped to business if specified)
    const landingSql = bizId
      ? `SELECT * FROM smart_order_images 
         WHERE image_type = 'landing' AND is_active = 1 AND(business_id = ? OR business_id IS NULL)
         ORDER BY(business_id = ?) DESC, id DESC LIMIT 1`
      : `SELECT * FROM smart_order_images 
         WHERE image_type = 'landing' AND is_active = 1 
         ORDER BY id DESC LIMIT 1`;
    const landingParams = bizId ? [bizId, bizId] : [];
    const [landingRows] = await db.query(landingSql, landingParams);
    const landingImage = landingRows.length > 0 ? formatImageRow(landingRows[0], req) : null;

    // 2. Fetch active Logo (scoped to business if specified)
    const logoSql = bizId
      ? `SELECT * FROM smart_order_images 
         WHERE image_type = 'logo' AND is_active = 1 AND(business_id = ? OR business_id IS NULL)
         ORDER BY(business_id = ?) DESC, id DESC LIMIT 1`
      : `SELECT * FROM smart_order_images 
         WHERE image_type = 'logo' AND is_active = 1 
         ORDER BY id DESC LIMIT 1`;
    const logoParams = bizId ? [bizId, bizId] : [];
    const [logoRows] = await db.query(logoSql, logoParams);
    const logo = logoRows.length > 0 ? formatImageRow(logoRows[0], req) : null;

    // 3. Fetch active Banner Images (scoped to business if specified)
    const bannerSql = bizId
      ? `SELECT * FROM smart_order_images 
         WHERE image_type = 'banner' AND is_active = 1 AND(business_id = ? OR business_id IS NULL)
         ORDER BY(business_id = ?) DESC, display_order ASC, id DESC`
      : `SELECT * FROM smart_order_images 
         WHERE image_type = 'banner' AND is_active = 1 
         ORDER BY display_order ASC, id DESC`;
    const bannerParams = bizId ? [bizId, bizId] : [];
    const [bannerRows] = await db.query(bannerSql, bannerParams);
    const bannerImages = bannerRows.map((r) => formatImageRow(r, req));

    // 4. Fetch Headline & Color configuration
    const config = await fetchHeadlineConfig(bizId);

    // If caller filtered by a specific type (e.g. ?type=banner or ?type=landing)
    let images = [];
    if (requestedType === 'landing') {
      images = landingImage ? [landingImage] : [];
    } else if (requestedType === 'logo') {
      images = logo ? [logo] : [];
    } else if (requestedType === 'banner') {
      images = bannerImages;
    } else {
      images = [
        ...(landingImage ? [landingImage] : []),
        ...(logo ? [logo] : []),
        ...bannerImages,
      ];
    }

    return res.status(200).json({
      success: true,
      business_id: bizId,
      landing_image: landingImage,
      logo,
      banner_images: bannerImages,
      config,
      images,
    });
  } catch (error) {
    console.error('getDisplayAssets error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to retrieve display assets.',
    });
  }
}

/**
 * GET /api/smart-order/images
 * Admin API to retrieve all uploaded images (both active and inactive).
 * Query params: type (optional: 'landing' | 'banner' | 'logo')
 */
async function getAllImages(req, res) {
  try {
    const { type } = req.query;
    const requestedType = type ? normalizeImageType(type) : null;
    const rawBiz = resolveBusinessIdFromReq(req);
    const bizId = rawBiz ? String(rawBiz).trim() : null;

    let sql = 'SELECT * FROM smart_order_images WHERE 1=1';
    const params = [];

    if (bizId) {
      sql += ' AND (business_id = ? OR business_id IS NULL)';
      params.push(bizId);
    }

    if (requestedType) {
      sql += ' AND image_type = ?';
      params.push(requestedType);
    }

    sql += ' ORDER BY image_type ASC, display_order ASC, id DESC';

    const [rows] = await db.query(sql, params);

    return res.status(200).json({
      success: true,
      business_id: bizId,
      count: rows.length,
      images: rows.map((r) => formatImageRow(r, req)),
    });
  } catch (error) {
    console.error('getAllImages error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch images.',
    });
  }
}

/**
 * POST /api/smart-order/images
 * Admin API to upload an image.
 * Multipart field 'image' + body 'image_type' ('landing' | 'banner' | 'logo') + optional 'title' + optional 'display_order'
 *
 * Rules:
 * - When Landing Image is uploaded: automatically deactivate previously active Landing Images.
 * - When Logo is uploaded: automatically deactivate previously active Logo.
 * - Multiple Banner Images can be active simultaneously.
 * - Newly uploaded images are active by default.
 */
async function uploadImage(req, res) {
  try {
    if (!req.file) {
      return res.status(400).json({
        success: false,
        message: 'No image file uploaded. Please select an image.',
      });
    }

    const rawType = req.body.image_type || req.body.type;
    const normType = normalizeImageType(rawType);

    if (!normType) {
      // Clean up uploaded file if invalid type
      const filePath = path.join(uploadDir, req.file.filename);
      if (fs.existsSync(filePath)) {
        try { fs.unlinkSync(filePath); } catch (e) {}
      }
      return res.status(400).json({
        success: false,
        message: 'Invalid image type. Allowed types: Landing Image, Banner Image, Logo.',
      });
    }

    const title = req.body.title ? String(req.body.title).trim() : null;
    const displayOrder = parseInt(req.body.display_order, 10) || 0;
    const relativeUrl = `/ uploads / ${ req.file.filename } `;

    const rawBiz = resolveBusinessIdFromReq(req);
    const bizId = rawBiz ? String(rawBiz).trim() : null;

    // Apply single-active exclusivity rules (scoped to business if specified)
    if (normType === 'landing') {
      if (bizId) {
        await db.query(
          "UPDATE smart_order_images SET is_active = 0 WHERE image_type = 'landing' AND business_id = ?",
          [bizId]
        );
      } else {
        await db.query(
          "UPDATE smart_order_images SET is_active = 0 WHERE image_type = 'landing'"
        );
      }
    } else if (normType === 'logo') {
      if (bizId) {
        await db.query(
          "UPDATE smart_order_images SET is_active = 0 WHERE image_type = 'logo' AND business_id = ?",
          [bizId]
        );
      } else {
        await db.query(
          "UPDATE smart_order_images SET is_active = 0 WHERE image_type = 'logo'"
        );
      }
    }

    // Insert new image as active (is_active = 1) with business_id
    const [result] = await db.query(
      `INSERT INTO smart_order_images(business_id, image_type, image_url, title, is_active, display_order)
  VALUES(?, ?, ?, ?, 1, ?)`,
      [bizId, normType, relativeUrl, title, displayOrder]
    );

    const [newRows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ?',
      [result.insertId]
    );

    return res.status(201).json({
      success: true,
      message: `${ normType.charAt(0).toUpperCase() + normType.slice(1) } image uploaded successfully.`,
      image: formatImageRow(newRows[0], req),
    });
  } catch (error) {
    console.error('uploadImage error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to upload image.',
    });
  }
}

/**
 * PATCH /api/smart-order/images/:id/toggle
 * PUT /api/smart-order/images/:id/status
 * Admin API to toggle or explicitly set active/inactive status.
 *
 * Rules:
 * - If activating a Landing Image: automatically deactivates any other Landing Image.
 * - If activating a Logo: automatically deactivates any other Logo.
 */
async function toggleImageStatus(req, res) {
  try {
    const id = parseInt(req.params.id, 10);
    if (!id || isNaN(id)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid image ID.',
      });
    }

    const [rows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ? LIMIT 1',
      [id]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Image not found.',
      });
    }

    const current = rows[0];
    let newStatus;
    if (req.body && req.body.is_active !== undefined) {
      newStatus = Boolean(req.body.is_active);
    } else {
      newStatus = !Boolean(current.is_active);
    }

    // If activating, enforce single-active rule for landing and logo
    if (newStatus) {
      if (current.image_type === 'landing') {
        await db.query(
          "UPDATE smart_order_images SET is_active = 0 WHERE image_type = 'landing' AND id != ?",
          [id]
        );
      } else if (current.image_type === 'logo') {
        await db.query(
          "UPDATE smart_order_images SET is_active = 0 WHERE image_type = 'logo' AND id != ?",
          [id]
        );
      }
    }

    await db.query(
      'UPDATE smart_order_images SET is_active = ? WHERE id = ?',
      [newStatus ? 1 : 0, id]
    );

    const [updatedRows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ?',
      [id]
    );

    return res.status(200).json({
      success: true,
      message: `Image ${ newStatus ? 'activated' : 'deactivated' } successfully.`,
      image: formatImageRow(updatedRows[0], req),
    });
  } catch (error) {
    console.error('toggleImageStatus error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update image status.',
    });
  }
}

/**
 * PUT /api/smart-order/images/:id
 * Admin API to update image title and/or display order.
 */
async function updateImageDetails(req, res) {
  try {
    const id = parseInt(req.params.id, 10);
    if (!id || isNaN(id)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid image ID.',
      });
    }

    const [rows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ? LIMIT 1',
      [id]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Image not found.',
      });
    }

    const current = rows[0];
    const title = req.body.title !== undefined ? String(req.body.title).trim() : current.title;
    const displayOrder =
      req.body.display_order !== undefined
        ? parseInt(req.body.display_order, 10) || 0
        : current.display_order;

    await db.query(
      'UPDATE smart_order_images SET title = ?, display_order = ? WHERE id = ?',
      [title, displayOrder, id]
    );

    const [updatedRows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ?',
      [id]
    );

    return res.status(200).json({
      success: true,
      message: 'Image updated successfully.',
      image: formatImageRow(updatedRows[0], req),
    });
  } catch (error) {
    console.error('updateImageDetails error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update image details.',
    });
  }
}

/**
 * DELETE /api/smart-order/images/:id
 * Admin API to delete an image record and remove its local file.
 */
async function deleteImage(req, res) {
  try {
    const id = parseInt(req.params.id, 10);
    if (!id || isNaN(id)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid image ID.',
      });
    }

    const [rows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ? LIMIT 1',
      [id]
    );

    if (rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Image not found.',
      });
    }

    const image = rows[0];

    // Delete record from database
    await db.query('DELETE FROM smart_order_images WHERE id = ?', [id]);

    // Remove file from disk if stored locally in /uploads
    if (image.image_url && image.image_url.includes('/uploads/')) {
      const filename = path.basename(image.image_url);
      const filePath = path.join(uploadDir, filename);
      if (fs.existsSync(filePath)) {
        try {
          fs.unlinkSync(filePath);
        } catch (fileErr) {
          console.warn('⚠️ Could not remove file from disk:', fileErr.message);
        }
      }
    }

    return res.status(200).json({
      success: true,
      message: 'Image deleted successfully.',
    });
  } catch (error) {
    console.error('deleteImage error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to delete image.',
    });
  }
}

/**
 * GET /api/smart-order/config
 * Public/Admin API to fetch Headline texts, color codes, and product layout.
 */
async function getConfig(req, res) {
  try {
    const rawBiz = req.businessId || resolveBusinessIdFromReq(req);
    const businessId = rawBiz ? String(rawBiz).trim() : null;
    const config = await fetchHeadlineConfig(businessId);
    return res.status(200).json({
      success: true,
      config,
    });
  } catch (error) {
    console.error('getConfig error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch configuration.',
    });
  }
}

/**
 * POST /api/smart-order/config
 * Admin API to update Headline texts, color codes, and product layout.
 * Body: { heading_1, color_1, heading_2, color_2, product_layout }
 */
async function saveConfig(req, res) {
  try {
    const rawBiz = req.businessId || resolveBusinessIdFromReq(req);
    if (!rawBiz) {
      return res.status(400).json({
        success: false,
        message: 'Business ID is required.',
      });
    }
    const businessId = String(rawBiz).trim();
    const body = req.body.config || req.body;
    const { heading_1, color_1, heading_2, color_2, product_layout, order_type, qr_order_type } = body;

    const updates = [];

    if (heading_1 !== undefined) {
      const val = String(heading_1).trim();
      updates.push({ key: 'smart_order_heading_1', val: val || 'Good Food,' });
    }

    if (color_1 !== undefined) {
      const val = String(color_1).trim();
      const validColor = isValidHexColor(val) ? val : '#111827';
      updates.push({ key: 'smart_order_color_1', val: validColor });
    }

    if (heading_2 !== undefined) {
      const val = String(heading_2).trim();
      updates.push({ key: 'smart_order_heading_2', val: val || 'Great Mood' });
    }

    if (color_2 !== undefined) {
      const val = String(color_2).trim();
      const validColor = isValidHexColor(val) ? val : '#16a34a';
      updates.push({ key: 'smart_order_color_2', val: validColor });
    }

    if (product_layout !== undefined) {
      const validLayout = String(product_layout).trim().toLowerCase() === 'layout_2' ? 'layout_2' : 'layout_1';
      updates.push({ key: 'smart_order_product_layout', val: validLayout });
    }

    for (const u of updates) {
      await db.execute(
        `INSERT INTO settings(business_id, setting_key, setting_value)
  VALUES(?, ?, ?)
         ON DUPLICATE KEY UPDATE setting_value = ? `,
        [businessId, u.key, u.val, u.val]
      );
    }

    const rawOrderType = order_type !== undefined ? order_type : qr_order_type;
    if (rawOrderType !== undefined) {
      await saveBusinessQrOrderType(businessId, rawOrderType);
    }

    const currentConfig = await fetchHeadlineConfig(businessId);

    return res.status(200).json({
      success: true,
      message: 'Configuration saved successfully.',
      business_id: businessId,
      order_type: currentConfig.order_type,
      config: currentConfig,
    });
  } catch (error) {
    console.error('saveConfig error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to save configuration.',
    });
  }
}

module.exports = {
  upload,
  handleUploadError,
  getDisplayAssets,
  getAllImages,
  uploadImage,
  toggleImageStatus,
  updateImageDetails,
  deleteImage,
  getConfig,
  saveConfig,
};
