import React, { useEffect, useRef, useState } from 'react';
import { FiImage, FiInfo, FiRefreshCw, FiTag, FiTrash2, FiUploadCloud, FiX } from 'react-icons/fi';
import { ADMIN_API_BASE, AdminApi, AdminSession } from '../adminApi';
import { formatDate, useAdminFeedback } from '../adminUi';
import './SmartOrderingPages.css';

const RULE_TIPS = {
  landing:
    'Landing Image: Only one Landing Image can be active at a time. Uploading or activating one automatically deactivates previous landing images.',
  banner:
    'Banner Images: Multiple banner images can be active simultaneously to form an auto-scrolling customer carousel.',
  logo:
    'Restaurant Logo: Displayed below the top header on the customer landing page with rounded corners.',
};

function resolveImgSrc(url) {
  if (!url) return '';
  if (url.startsWith('http://') || url.startsWith('https://') || url.startsWith('data:')) return url;
  return `${ADMIN_API_BASE}${url.startsWith('/') ? '' : '/'}${url}`;
}

export default function SmartOrderingBannersPage({ businessId }) {
  const { toast, confirm } = useAdminFeedback();
  const [images, setImages] = useState([]);
  const [displayAssets, setDisplayAssets] = useState(null);
  const [filter, setFilter] = useState('all');

  const [imageType, setImageType] = useState('landing');
  const [title, setTitle] = useState('');
  const [selectedFile, setSelectedFile] = useState(null);
  const [previewUrl, setPreviewUrl] = useState('');
  const [dragover, setDragover] = useState(false);
  const [uploading, setUploading] = useState(false);
  const fileInputRef = useRef(null);

  const loadAll = async () => {
    try {
      const [imgRes, dispRes] = await Promise.all([
        AdminApi.get('/api/smart-order/images'),
        AdminApi.get('/api/smart-order/display-assets'),
      ]);
      setImages(imgRes.images || []);
      setDisplayAssets(dispRes || null);
    } catch (err) {
      toast(err.message || 'Failed to load images.', 'error');
    }
  };

  useEffect(() => {
    loadAll();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const handleFile = (file) => {
    if (!file) return;
    const valid = ['image/png', 'image/jpeg', 'image/jpg', 'image/webp', 'image/gif', 'image/svg+xml'];
    if (!valid.includes(file.type.toLowerCase())) {
      toast('Please select a PNG, JPG, WEBP, GIF, or SVG image file.', 'error');
      return;
    }
    if (file.size > 10 * 1024 * 1024) {
      toast('Image file exceeds 10 MB limit.', 'error');
      return;
    }
    if (previewUrl) URL.revokeObjectURL(previewUrl);
    setSelectedFile(file);
    setPreviewUrl(URL.createObjectURL(file));
  };

  const clearSelectedFile = () => {
    setSelectedFile(null);
    if (previewUrl) URL.revokeObjectURL(previewUrl);
    setPreviewUrl('');
    if (fileInputRef.current) fileInputRef.current.value = '';
  };

  const handleUpload = async (e) => {
    e.preventDefault();
    if (!selectedFile) return toast('Please select an image file to upload.', 'error');

    const fd = new FormData();
    fd.append('image', selectedFile);
    fd.append('image_type', imageType);
    if (title.trim()) fd.append('title', title.trim());

    setUploading(true);
    try {
      const headers = { Authorization: `Bearer ${AdminSession.token()}` };
      if (businessId) headers['X-Business-Id'] = String(businessId);
      const res = await fetch(`${ADMIN_API_BASE}/api/smart-order/images`, {
        method: 'POST',
        headers,
        body: fd,
      });
      const payload = await res.json();
      if (!res.ok || payload.success === false) {
        throw new Error(payload.message || 'Upload failed');
      }
      toast(payload.message || 'Image uploaded successfully.', 'success');
      clearSelectedFile();
      setTitle('');
      await loadAll();
    } catch (err) {
      toast(err.message || 'Image upload failed.', 'error');
    } finally {
      setUploading(false);
    }
  };

  const handleToggle = async (img, checked) => {
    try {
      const res = await AdminApi.patch(`/api/smart-order/images/${img.id}/toggle`, { is_active: checked });
      if (img.image_type === 'landing' && checked) {
        toast('Landing Image activated. Previously active landing image was deactivated.', 'success');
      } else if (img.image_type === 'logo' && checked) {
        toast('Logo activated. Previously active logo was deactivated.', 'success');
      } else {
        toast(res.message || 'Image status updated.', 'success');
      }
      await loadAll();
    } catch (err) {
      toast(err.message || 'Failed to update image status.', 'error');
    }
  };

  const handleDelete = async (img) => {
    const ok = await confirm({
      title: 'Delete Image Asset?',
      itemName: img.title || `${img.image_type} asset`,
      message: 'Are you sure you want to delete this image? If currently active, it will stop appearing on customer devices.',
      confirmLabel: 'Delete Image',
      danger: true,
    });
    if (!ok) return;
    try {
      await AdminApi.del(`/api/smart-order/images/${img.id}`);
      toast('Image deleted successfully.', 'success');
      await loadAll();
    } catch (err) {
      toast(err.message || 'Failed to delete image.', 'error');
    }
  };

  const landingCount = images.filter((i) => i.image_type === 'landing').length;
  const bannerCount = images.filter((i) => i.image_type === 'banner').length;
  const logoCount = images.filter((i) => i.image_type === 'logo').length;
  const filtered = images.filter((i) => filter === 'all' || i.image_type === filter);

  const activeLanding = displayAssets?.landing_image;
  const activeLogo = displayAssets?.logo;
  const activeBanners = displayAssets?.banner_images || [];

  return (
    <div className="so-page">
      <header className="so-head">
        <div className="so-head-left">
          <div className="so-head-icon">
            <FiImage />
          </div>
          <div>
            <h1>Banner &amp; Image Management</h1>
            <p>Upload landing backgrounds, carousel banners, and restaurant branding logos.</p>
          </div>
        </div>
      </header>

      {/* Active Assets Summary */}
      <section className="so-summary-grid">
        <div className="so-summary-card">
          <div className="so-summary-thumb">
            {activeLanding ? (
              <img src={resolveImgSrc(activeLanding.full_url || activeLanding.image_url)} alt="Landing" />
            ) : (
              <FiImage />
            )}
          </div>
          <div>
            <div style={{ fontSize: 11, fontWeight: 700, color: '#64748b', textTransform: 'uppercase' }}>
              Active Landing Image
            </div>
            <div style={{ fontSize: 15, fontWeight: 700, margin: '3px 0' }}>
              {activeLanding ? activeLanding.title || 'Landing Background' : 'No Active Landing Image'}
            </div>
            <span className={`adm-badge ${activeLanding ? 'adm-badge-green' : 'adm-badge-gray'}`}>
              {activeLanding ? 'Active (Live)' : 'Inactive'}
            </span>
          </div>
        </div>

        <div className="so-summary-card">
          <div className="so-summary-thumb logo">
            {activeLogo ? (
              <img src={resolveImgSrc(activeLogo.full_url || activeLogo.image_url)} alt="Logo" />
            ) : (
              <FiTag />
            )}
          </div>
          <div>
            <div style={{ fontSize: 11, fontWeight: 700, color: '#64748b', textTransform: 'uppercase' }}>
              Active Brand Logo
            </div>
            <div style={{ fontSize: 15, fontWeight: 700, margin: '3px 0' }}>
              {activeLogo ? activeLogo.title || 'Brand Logo' : 'No Active Logo'}
            </div>
            <span className={`adm-badge ${activeLogo ? 'adm-badge-green' : 'adm-badge-gray'}`}>
              {activeLogo ? 'Active (Live)' : 'Inactive'}
            </span>
          </div>
        </div>

        <div className="so-summary-card">
          <div className="so-summary-thumb">
            {activeBanners.length > 0 ? (
              <img src={resolveImgSrc(activeBanners[0].full_url || activeBanners[0].image_url)} alt="Banner" />
            ) : (
              <FiImage />
            )}
          </div>
          <div>
            <div style={{ fontSize: 11, fontWeight: 700, color: '#64748b', textTransform: 'uppercase' }}>
              Promotional Carousel
            </div>
            <div style={{ fontSize: 15, fontWeight: 700, margin: '3px 0' }}>
              {activeBanners.length} Active Banner{activeBanners.length === 1 ? '' : 's'}
            </div>
            <span className={`adm-badge ${activeBanners.length > 0 ? 'adm-badge-green' : 'adm-badge-gray'}`}>
              {activeBanners.length > 0 ? 'Carousel Active' : 'No active banners'}
            </span>
          </div>
        </div>
      </section>

      {/* Upload New Image Card */}
      <section className="so-card" style={{ marginBottom: 22 }}>
        <h3 style={{ margin: '0 0 16px', fontSize: 17, fontWeight: 800, display: 'flex', alignItems: 'center', gap: 8 }}>
          <FiUploadCloud /> Upload Customer App Asset
        </h3>

        <form onSubmit={handleUpload}>
          <div className="so-upload-grid">
            <div>
              <div className="adm-field">
                <label className="adm-label">Asset Category *</label>
                <select className="adm-select" value={imageType} onChange={(e) => setImageType(e.target.value)}>
                  <option value="landing">Landing Page Background Image</option>
                  <option value="banner">Promotional Carousel Banner</option>
                  <option value="logo">Restaurant Brand Logo</option>
                </select>
              </div>

              <div className="adm-field">
                <label className="adm-label">Asset Title / Label (Optional)</label>
                <input
                  type="text"
                  className="adm-input"
                  placeholder="e.g. Weekend Chef Special"
                  value={title}
                  onChange={(e) => setTitle(e.target.value)}
                />
              </div>

              <div className="so-rule-tip">
                <FiInfo style={{ flexShrink: 0, marginTop: 2 }} />
                <span>{RULE_TIPS[imageType]}</span>
              </div>
            </div>

            <div>
              <input
                ref={fileInputRef}
                type="file"
                accept="image/png,image/jpeg,image/webp,image/gif,image/svg+xml"
                style={{ display: 'none' }}
                onChange={(e) => handleFile(e.target.files?.[0])}
              />

              {!previewUrl ? (
                <div
                  className={`so-dropzone ${dragover ? 'dragover' : ''}`}
                  onClick={() => fileInputRef.current?.click()}
                  onDragOver={(e) => {
                    e.preventDefault();
                    setDragover(true);
                  }}
                  onDragLeave={() => setDragover(false)}
                  onDrop={(e) => {
                    e.preventDefault();
                    setDragover(false);
                    handleFile(e.dataTransfer.files?.[0]);
                  }}
                >
                  <FiUploadCloud size={36} color="#16a34a" />
                  <div style={{ fontWeight: 700, color: '#334155', fontSize: 14 }}>
                    Click to select or drag &amp; drop an image
                  </div>
                  <div style={{ fontSize: 12, color: '#64748b' }}>PNG, JPG, WEBP, GIF, SVG · Max 10 MB</div>
                </div>
              ) : (
                <div className="so-preview-box">
                  <img src={previewUrl} alt="Upload preview" />
                  <button
                    type="button"
                    onClick={clearSelectedFile}
                    style={{
                      position: 'absolute',
                      top: 8,
                      right: 8,
                      background: 'rgba(15,23,42,0.75)',
                      color: '#fff',
                      border: 'none',
                      borderRadius: 999,
                      width: 28,
                      height: 28,
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      cursor: 'pointer',
                    }}
                  >
                    <FiX />
                  </button>
                </div>
              )}

              <div className="so-upload-submit" style={{ marginTop: 14, display: 'flex', justifyContent: 'flex-end' }}>
                <button
                  type="submit"
                  className="adm-btn adm-btn-primary"
                  disabled={!selectedFile || uploading}
                >
                  <FiUploadCloud />
                  <span>{uploading ? 'Uploading…' : 'Upload & Save Asset'}</span>
                </button>
              </div>
            </div>
          </div>
        </form>
      </section>

      {/* Gallery */}
      <section className="so-card">
        <div className="so-gallery-tabs">
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            {[
              { key: 'all', label: 'All Assets', count: images.length },
              { key: 'landing', label: 'Landing', count: landingCount },
              { key: 'banner', label: 'Banners', count: bannerCount },
              { key: 'logo', label: 'Logo', count: logoCount },
            ].map((tb) => (
              <button
                key={tb.key}
                type="button"
                className={`so-tab-btn ${filter === tb.key ? 'active' : ''}`}
                onClick={() => setFilter(tb.key)}
              >
                <span>{tb.label}</span>
                <span
                  style={{
                    fontSize: 11,
                    padding: '1px 7px',
                    borderRadius: 999,
                    background: 'rgba(0,0,0,0.08)',
                  }}
                >
                  {tb.count}
                </span>
              </button>
            ))}
          </div>

          <button type="button" className="adm-btn adm-btn-secondary adm-btn-sm" onClick={loadAll}>
            <FiRefreshCw /> Refresh
          </button>
        </div>

        {!filtered.length ? (
          <div style={{ padding: 40, textAlign: 'center', color: '#64748b' }}>
            No images uploaded for this filter yet.
          </div>
        ) : (
          <div className="so-image-grid">
            {filtered.map((img) => {
              const typeLabel =
                img.image_type === 'landing' ? 'Landing Image' : img.image_type === 'banner' ? 'Banner Image' : 'Logo';
              return (
                <div key={img.id} className="so-img-card">
                  <div className={`so-img-thumb ${img.image_type === 'logo' ? 'logo' : ''}`}>
                    <span className="so-type-badge">{typeLabel}</span>
                    <img
                      src={resolveImgSrc(img.full_url || img.image_url)}
                      alt={img.title || typeLabel}
                      loading="lazy"
                    />
                  </div>
                  <div className="so-img-card-body" style={{ padding: 14, display: 'flex', flexDirection: 'column', gap: 10 }}>
                    <div>
                      <div style={{ fontWeight: 700, fontSize: 14, color: '#0f172a', wordBreak: 'break-word' }}>
                        {img.title || 'Untitled Asset'}
                      </div>
                      <div style={{ fontSize: 12, color: '#64748b', marginTop: 2 }}>{formatDate(img.created_at)}</div>
                    </div>
                    <div className="so-img-card-actions" style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                      <label style={{ display: 'flex', alignItems: 'center', gap: 8, cursor: 'pointer' }}>
                        <span className="adm-switch">
                          <input
                            type="checkbox"
                            checked={Boolean(img.is_active)}
                            onChange={(e) => handleToggle(img, e.target.checked)}
                          />
                          <span className="adm-switch-slider" />
                        </span>
                        <span style={{ fontSize: 12.5, fontWeight: 700, color: img.is_active ? '#15803d' : '#64748b' }}>
                          {img.is_active ? 'Active' : 'Inactive'}
                        </span>
                      </label>

                      <button
                        type="button"
                        className="adm-act-btn delete"
                        onClick={() => handleDelete(img)}
                      >
                        <FiTrash2 /> Delete
                      </button>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </section>
    </div>
  );
}
