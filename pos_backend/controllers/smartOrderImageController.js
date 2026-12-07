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
const {
  extractRawLocationId,
  buildJunctionLocationFilterSql,
  resolveWriteLocationIds,
  hydrateLocationsMap,
  syncEntityLocations,
  getDefaultLocationForBusiness,
} = require('../utils/locationValidator');

async function resolveImageReadLocationId(req, businessId) {
  if (req?.locationScope === 'single' && req.locationId) return Number(req.locationId);
  const rawTableId = req?.query?.tableId || req?.query?.table_id || null;
  if (rawTableId && businessId && !isNaN(parseInt(rawTableId, 10))) {
    const [tRows] = await db.execute(
      'SELECT location_id FROM tables WHERE id = ? AND business_id = ? LIMIT 1',
      [parseInt(rawTableId, 10), businessId]
    );
    if (tRows.length > 0 && tRows[0].location_id) return Number(tRows[0].location_id);
  }
  if (businessId) {
    const def = await getDefaultLocationForBusiness(businessId, db);
    if (def) return Number(def.id);
  }
  return null;
}

async function authorizeSmartOrderImageAccess(imageRow, businessId, req) {
  if (!imageRow) return false;
  if (businessId && imageRow.business_id && String(imageRow.business_id).trim() !== String(businessId).trim()) {
    return false;
  }
  if (!req || !req.locationScope) return true;
  const [locRows] = await db.execute(
    'SELECT location_id FROM smart_order_image_locations WHERE image_id = ?',
    [imageRow.id]
  );
  if (locRows.length === 0) return true;
  const imgLocs = locRows.map((r) => Number(r.location_id));
  if (req.locationScope === 'all') {
    return Array.isArray(req.locationIds) && imgLocs.some((id) => req.locationIds.includes(id));
  }
  return imgLocs.includes(Number(req.locationId));
}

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
function formatImageRow(row, req, locs = []) {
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
    location_id: locs[0]?.id || null,
    location_ids: locs.map((l) => l.id),
    locations: locs,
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
async function fetchHeadlineConfig(businessId = null, locationId = null) {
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
  if (locationId && Number.isFinite(Number(locationId)) && Number(locationId) > 0) {
    sql += ' AND location_id = ?';
    params.push(Number(locationId));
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
    const locId = await resolveImageReadLocationId(req, bizId);
    const imgLocClause = locId
      ? ' AND EXISTS (SELECT 1 FROM smart_order_image_locations soil WHERE soil.image_id = soi.id AND soil.location_id = ?)'
      : '';

    // 1. Fetch active Landing Image (scoped to business & location if specified)
    const landingSql = bizId
      ? `SELECT soi.* FROM smart_order_images soi
         WHERE soi.image_type = 'landing' AND soi.is_active = 1 AND(soi.business_id = ? OR soi.business_id IS NULL)${imgLocClause}
         ORDER BY(soi.business_id = ?) DESC, soi.id DESC LIMIT 1`
      : `SELECT soi.* FROM smart_order_images soi
         WHERE soi.image_type = 'landing' AND soi.is_active = 1${imgLocClause}
         ORDER BY soi.id DESC LIMIT 1`;
    const landingParams = bizId
      ? [...(locId ? [bizId, locId] : [bizId]), bizId]
      : (locId ? [locId] : []);
    const [landingRows] = await db.query(landingSql, landingParams);

    // 2. Fetch active Logo (scoped to business & location if specified)
    const logoSql = bizId
      ? `SELECT soi.* FROM smart_order_images soi
         WHERE soi.image_type = 'logo' AND soi.is_active = 1 AND(soi.business_id = ? OR soi.business_id IS NULL)${imgLocClause}
         ORDER BY(soi.business_id = ?) DESC, soi.id DESC LIMIT 1`
      : `SELECT soi.* FROM smart_order_images soi
         WHERE soi.image_type = 'logo' AND soi.is_active = 1${imgLocClause}
         ORDER BY soi.id DESC LIMIT 1`;
    const logoParams = bizId
      ? [...(locId ? [bizId, locId] : [bizId]), bizId]
      : (locId ? [locId] : []);
    const [logoRows] = await db.query(logoSql, logoParams);

    // 3. Fetch active Banner Images (scoped to business & location if specified)
    const bannerSql = bizId
      ? `SELECT soi.* FROM smart_order_images soi
         WHERE soi.image_type = 'banner' AND soi.is_active = 1 AND(soi.business_id = ? OR soi.business_id IS NULL)${imgLocClause}
         ORDER BY(soi.business_id = ?) DESC, soi.display_order ASC, soi.id DESC`
      : `SELECT soi.* FROM smart_order_images soi
         WHERE soi.image_type = 'banner' AND soi.is_active = 1${imgLocClause}
         ORDER BY soi.display_order ASC, soi.id DESC`;
    const bannerParams = bizId
      ? [...(locId ? [bizId, locId] : [bizId]), bizId]
      : (locId ? [locId] : []);
    const [bannerRows] = await db.query(bannerSql, bannerParams);

    const allAssetIds = [
      ...landingRows.map((r) => r.id),
      ...logoRows.map((r) => r.id),
      ...bannerRows.map((r) => r.id),
    ];
    const assetLocMap = await hydrateLocationsMap('smart_order_image_locations', 'image_id', allAssetIds, db);
    const landingImage = landingRows.length > 0 ? formatImageRow(landingRows[0], req, assetLocMap.get(Number(landingRows[0].id)) || []) : null;
    const logo = logoRows.length > 0 ? formatImageRow(logoRows[0], req, assetLocMap.get(Number(logoRows[0].id)) || []) : null;
    const bannerImages = bannerRows.map((r) => formatImageRow(r, req, assetLocMap.get(Number(r.id)) || []));

    // 4. Fetch Headline & Color configuration
    const config = await fetchHeadlineConfig(bizId, locId);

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
      location_id: locId,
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

    const locFilter = buildJunctionLocationFilterSql('smart_order_image_locations', 'image_id', 'soi', req);

    let sql = `SELECT soi.* FROM smart_order_images soi WHERE ${locFilter.clause}`;
    const params = [...locFilter.params];

    if (bizId) {
      sql += ' AND (soi.business_id = ? OR soi.business_id IS NULL)';
      params.push(bizId);
    }

    if (requestedType) {
      sql += ' AND soi.image_type = ?';
      params.push(requestedType);
    }

    sql += ' ORDER BY soi.image_type ASC, soi.display_order ASC, soi.id DESC';

    const [rows] = await db.query(sql, params);
    const locMap = await hydrateLocationsMap('smart_order_image_locations', 'image_id', rows.map((r) => r.id), db);

    return res.status(200).json({
      success: true,
      business_id: bizId,
      count: rows.length,
      images: rows.map((r) => formatImageRow(r, req, locMap.get(Number(r.id)) || [])),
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

    const locCheck = await resolveWriteLocationIds(req, { multi: true });
    if (!locCheck.valid) {
      const filePath = path.join(uploadDir, req.file.filename);
      if (fs.existsSync(filePath)) {
        try { fs.unlinkSync(filePath); } catch (e) {}
      }
      return res.status(locCheck.statusCode || 400).json({
        success: false,
        message: locCheck.message,
      });
    }
    const writeLocationIds = locCheck.locationIds;
    const locPlaceholders = writeLocationIds.map(() => '?').join(', ');

    // Apply single-active exclusivity rules (scoped to business & selected locations)
    if (normType === 'landing') {
      if (bizId) {
        await db.query(
          `UPDATE smart_order_images soi
              SET soi.is_active = 0
            WHERE soi.image_type = 'landing' AND soi.business_id = ?
              AND EXISTS (SELECT 1 FROM smart_order_image_locations soil WHERE soil.image_id = soi.id AND soil.location_id IN (${locPlaceholders}))`,
          [bizId, ...writeLocationIds]
        );
      } else {
        await db.query(
          `UPDATE smart_order_images soi
              SET soi.is_active = 0
            WHERE soi.image_type = 'landing'
              AND EXISTS (SELECT 1 FROM smart_order_image_locations soil WHERE soil.image_id = soi.id AND soil.location_id IN (${locPlaceholders}))`,
          writeLocationIds
        );
      }
    } else if (normType === 'logo') {
      if (bizId) {
        await db.query(
          `UPDATE smart_order_images soi
              SET soi.is_active = 0
            WHERE soi.image_type = 'logo' AND soi.business_id = ?
              AND EXISTS (SELECT 1 FROM smart_order_image_locations soil WHERE soil.image_id = soi.id AND soil.location_id IN (${locPlaceholders}))`,
          [bizId, ...writeLocationIds]
        );
      } else {
        await db.query(
          `UPDATE smart_order_images soi
              SET soi.is_active = 0
            WHERE soi.image_type = 'logo'
              AND EXISTS (SELECT 1 FROM smart_order_image_locations soil WHERE soil.image_id = soi.id AND soil.location_id IN (${locPlaceholders}))`,
          writeLocationIds
        );
      }
    }

    // Insert new image as active (is_active = 1) with business_id
    const [result] = await db.query(
      `INSERT INTO smart_order_images(business_id, image_type, image_url, title, is_active, display_order)
  VALUES(?, ?, ?, ?, 1, ?)`,
      [bizId, normType, relativeUrl, title, displayOrder]
    );
    await syncEntityLocations(db, 'smart_order_image_locations', 'image_id', bizId, result.insertId, writeLocationIds);

    const [newRows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ?',
      [result.insertId]
    );
    const locMap = await hydrateLocationsMap('smart_order_image_locations', 'image_id', [result.insertId], db);

    return res.status(201).json({
      success: true,
      message: `${ normType.charAt(0).toUpperCase() + normType.slice(1) } image uploaded successfully.`,
      image: formatImageRow(newRows[0], req, locMap.get(Number(result.insertId)) || []),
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

    const rawBiz = resolveBusinessIdFromReq(req);
    const bizId = rawBiz ? String(rawBiz).trim() : null;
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
    if (!(await authorizeSmartOrderImageAccess(current, bizId, req))) {
      return res.status(403).json({
        success: false,
        message: 'You do not have permission to modify this image for the selected location.',
      });
    }
    let newStatus;
    if (req.body && req.body.is_active !== undefined) {
      newStatus = Boolean(req.body.is_active);
    } else {
      newStatus = !Boolean(current.is_active);
    }

    // If activating, enforce single-active rule for landing and logo within this image's locations
    if (newStatus && (current.image_type === 'landing' || current.image_type === 'logo')) {
      const [curLocRows] = await db.query('SELECT location_id FROM smart_order_image_locations WHERE image_id = ?', [id]);
      const curLocIds = curLocRows.map((r) => Number(r.location_id));
      if (curLocIds.length > 0) {
        const lph = curLocIds.map(() => '?').join(', ');
        await db.query(
          `UPDATE smart_order_images soi
              SET soi.is_active = 0
            WHERE soi.image_type = ? AND soi.id != ?
              AND EXISTS (SELECT 1 FROM smart_order_image_locations soil WHERE soil.image_id = soi.id AND soil.location_id IN (${lph}))`,
          [current.image_type, id, ...curLocIds]
        );
      } else {
        await db.query(
          'UPDATE smart_order_images SET is_active = 0 WHERE image_type = ? AND business_id = ? AND id != ?',
          [current.image_type, current.business_id, id]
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
    const locMap = await hydrateLocationsMap('smart_order_image_locations', 'image_id', [id], db);

    return res.status(200).json({
      success: true,
      message: `Image ${ newStatus ? 'activated' : 'deactivated' } successfully.`,
      image: formatImageRow(updatedRows[0], req, locMap.get(id) || []),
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

    const rawBiz = resolveBusinessIdFromReq(req);
    const bizId = rawBiz ? String(rawBiz).trim() : null;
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
    if (!(await authorizeSmartOrderImageAccess(current, bizId, req))) {
      return res.status(403).json({
        success: false,
        message: 'You do not have permission to edit this image for the selected location.',
      });
    }

    let nextLocationIds = null;
    if (req.body?.location_ids !== undefined || req.body?.location_id !== undefined) {
      const locCheck = await resolveWriteLocationIds(req, { multi: true });
      if (!locCheck.valid) {
        return res.status(locCheck.statusCode || 400).json({
          success: false,
          message: locCheck.message,
        });
      }
      nextLocationIds = locCheck.locationIds;
    }

    const title = req.body.title !== undefined ? String(req.body.title).trim() : current.title;
    const displayOrder =
      req.body.display_order !== undefined
        ? parseInt(req.body.display_order, 10) || 0
        : current.display_order;

    await db.query(
      'UPDATE smart_order_images SET title = ?, display_order = ? WHERE id = ?',
      [title, displayOrder, id]
    );
    if (nextLocationIds) {
      await syncEntityLocations(db, 'smart_order_image_locations', 'image_id', current.business_id || bizId, id, nextLocationIds);
    }

    const [updatedRows] = await db.query(
      'SELECT * FROM smart_order_images WHERE id = ?',
      [id]
    );
    const locMap = await hydrateLocationsMap('smart_order_image_locations', 'image_id', [id], db);

    return res.status(200).json({
      success: true,
      message: 'Image updated successfully.',
      image: formatImageRow(updatedRows[0], req, locMap.get(id) || []),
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

    const rawBiz = resolveBusinessIdFromReq(req);
    const bizId = rawBiz ? String(rawBiz).trim() : null;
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
    if (!(await authorizeSmartOrderImageAccess(image, bizId, req))) {
      return res.status(403).json({
        success: false,
        message: 'You do not have permission to delete this image for the selected location.',
      });
    }

    // Delete junction rows and record from database
    await db.query('DELETE FROM smart_order_image_locations WHERE image_id = ?', [id]);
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
    const locId = await resolveImageReadLocationId(req, businessId);
    const config = await fetchHeadlineConfig(businessId, locId);
    return res.status(200).json({
      success: true,
      location_id: locId,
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
    const locCheck = await resolveWriteLocationIds(req, { multi: false, requireActive: false });
    if (!locCheck.valid) {
      return res.status(locCheck.statusCode || 400).json({
        success: false,
        message: locCheck.message,
      });
    }
    const targetLocationId = locCheck.locationIds[0];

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
        `INSERT INTO settings(business_id, location_id, setting_key, setting_value)
  VALUES(?, ?, ?, ?)
         ON DUPLICATE KEY UPDATE setting_value = ? `,
        [businessId, targetLocationId, u.key, u.val, u.val]
      );
    }

    const rawOrderType = order_type !== undefined ? order_type : qr_order_type;
    if (rawOrderType !== undefined) {
      await saveBusinessQrOrderType(businessId, rawOrderType, targetLocationId);
    }

    const currentConfig = await fetchHeadlineConfig(businessId, targetLocationId);

    return res.status(200).json({
      success: true,
      message: 'Configuration saved successfully.',
      business_id: businessId,
      location_id: targetLocationId,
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
