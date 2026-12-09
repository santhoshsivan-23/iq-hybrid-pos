import React, { useEffect, useState } from 'react';
import {
  FiGrid,
  FiInfo,
  FiList,
  FiRefreshCw,
  FiRotateCcw,
  FiSave,
  FiSearch,
  FiSliders,
  FiTrendingUp,
} from 'react-icons/fi';
import { ADMIN_API_BASE, AdminApi, useAdminLocation } from '../adminApi';
import { useAdminFeedback } from '../adminUi';
import './SmartOrderingPages.css';

const SWATCHES_1 = ['#111827', '#000000', '#1e3a8a', '#991b1b', '#0f766e'];
const SWATCHES_2 = ['#16a34a', '#22c55e', '#eab308', '#ef4444', '#8b5cf6'];

function isValidHex(hex) {
  return /^#([A-Fa-f0-9]{3}|[A-Fa-f0-9]{6})$/.test(hex);
}

export default function SmartOrderingConfigPage({ businessId }) {
  const { toast } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();

  const [heading1, setHeading1] = useState('Good Food,');
  const [color1, setColor1] = useState('#111827');
  const [heading2, setHeading2] = useState('Great Mood');
  const [color2, setColor2] = useState('#16a34a');
  const [productLayout, setProductLayout] = useState('layout_1');
  const [orderType, setOrderType] = useState(0);
  const [savingConfig, setSavingConfig] = useState(false);

  const [recEnabled, setRecEnabled] = useState(false);
  const [recProducts, setRecProducts] = useState([]);
  const [savingRec, setSavingRec] = useState(false);

  const bizQuery = businessId ? `?business_id=${encodeURIComponent(businessId)}` : '';

  const applyConfigValues = (cfg) => {
    if (!cfg) return;
    if (cfg.heading_1 !== undefined) setHeading1(cfg.heading_1);
    if (cfg.color_1) setColor1(cfg.color_1.toUpperCase());
    if (cfg.heading_2 !== undefined) setHeading2(cfg.heading_2);
    if (cfg.color_2) setColor2(cfg.color_2.toUpperCase());
    setProductLayout(cfg.product_layout === 'layout_2' ? 'layout_2' : 'layout_1');
    const rawOrder = cfg.order_type !== undefined ? cfg.order_type : cfg.qr_order_type;
    setOrderType(Number(rawOrder) === 1 || String(rawOrder).toLowerCase() === 'static' ? 1 : 0);
  };

  useEffect(() => {
    const reqOpts = writeLocationId ? { locationId: writeLocationId } : undefined;
    AdminApi.get(`/api/smart-order/config${bizQuery}`, reqOpts)
      .then((res) => {
        if (res?.config) applyConfigValues(res.config);
      })
      .catch((err) => toast(`Failed to load headline configuration: ${err.message}`, 'error'));

    AdminApi.get(`/api/smart-order/recommended-config${bizQuery}`, reqOpts)
      .then((res) => {
        if (res) {
          setRecEnabled(Boolean(res.enabled));
          setRecProducts(res.products || []);
        }
      })
      .catch(() => setRecEnabled(false));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, locVersion]);

  const handleSaveConfig = async (e) => {
    e.preventDefault();
    if (!isValidHex(color1.trim())) return toast('Please enter a valid hex color for Heading 1.', 'error');
    if (!isValidHex(color2.trim())) return toast('Please enter a valid hex color for Heading 2.', 'error');

    setSavingConfig(true);
    try {
      const res = await AdminApi.post(
        `/api/smart-order/config${bizQuery}`,
        {
          business_id: businessId,
          ...(writeLocationId ? { location_id: writeLocationId } : {}),
          heading_1: heading1.trim() || 'Good Food,',
          color_1: color1.trim() || '#111827',
          heading_2: heading2.trim() || 'Great Mood',
          color_2: color2.trim() || '#16a34a',
          product_layout: productLayout,
          order_type: orderType,
        },
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      if (res.config) applyConfigValues(res.config);
      toast(res.message || 'Smart Ordering configuration saved successfully.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to save configuration.', 'error');
    } finally {
      setSavingConfig(false);
    }
  };

  const handleSaveRec = async () => {
    setSavingRec(true);
    try {
      const res = await AdminApi.post(
        `/api/smart-order/recommended-config${bizQuery}`,
        {
          enabled: recEnabled,
          ...(writeLocationId ? { location_id: writeLocationId } : {}),
        },
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      setRecProducts(res.products || []);
      setRecEnabled(Boolean(res.enabled));
      toast(res.message || 'Recommended Products setting saved successfully.', 'success');
    } catch (err) {
      toast(err.message || 'Failed to save Recommended Products setting.', 'error');
    } finally {
      setSavingRec(false);
    }
  };

  return (
    <div className="so-page" style={{ maxWidth: 960 }}>
      <header className="so-head">
        <div className="so-head-left">
          <div className="so-head-icon">
            <FiSliders />
          </div>
          <div>
            <h1>Smart Ordering Configuration</h1>
            <p>Configure customer ordering headline text lines, brand colors, product grid layout, and QR mode.</p>
          </div>
        </div>
      </header>

      {/* Main Config Card */}
      <section className="so-card" style={{ marginBottom: 22 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 20, paddingBottom: 14, borderBottom: '1px solid #edf0f5', flexWrap: 'wrap', gap: 10 }}>
          <div>
            <h2 style={{ margin: '0 0 4px', fontSize: 18, fontWeight: 800 }}>Headline &amp; Color Configuration</h2>
            <p style={{ margin: 0, fontSize: 13, color: '#64748b' }}>
              Configure both headline text fields and their custom color codes displayed on the customer ordering screen.
            </p>
          </div>
          <span className="adm-badge adm-badge-green">Live Customer Header</span>
        </div>

        <form onSubmit={handleSaveConfig}>
          <div className="so-config-section">
            <div>
              {/* Heading 1 */}
              <div className="so-field-group">
                <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 8, fontSize: 13.5, fontWeight: 700 }}>
                  <span>Heading 1 (First Line):</span>
                  <span style={{ fontSize: 11, color: '#64748b' }}>Line 1 Text &amp; Color</span>
                </div>
                <input
                  type="text"
                  className="adm-input"
                  style={{ marginBottom: 12, fontWeight: 600 }}
                  value={heading1}
                  onChange={(e) => setHeading1(e.target.value)}
                  required
                />
                <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
                  <input
                    type="color"
                    value={isValidHex(color1) ? color1 : '#111827'}
                    onChange={(e) => setColor1(e.target.value.toUpperCase())}
                    style={{ width: 42, height: 38, border: '1px solid #cbd5e1', borderRadius: 8, cursor: 'pointer' }}
                  />
                  <input
                    type="text"
                    className="adm-input"
                    style={{ width: 105, fontFamily: 'monospace', fontWeight: 700 }}
                    maxLength={7}
                    value={color1}
                    onChange={(e) => {
                      let v = e.target.value.trim();
                      if (v && !v.startsWith('#')) v = `#${v}`;
                      setColor1(v.toUpperCase());
                    }}
                  />
                  <div style={{ display: 'flex', gap: 6, marginLeft: 'auto' }}>
                    {SWATCHES_1.map((c) => (
                      <div
                        key={c}
                        className="so-swatch-chip"
                        style={{ background: c }}
                        onClick={() => setColor1(c.toUpperCase())}
                        title={c}
                      />
                    ))}
                  </div>
                </div>
              </div>

              {/* Heading 2 */}
              <div className="so-field-group">
                <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 8, fontSize: 13.5, fontWeight: 700 }}>
                  <span>Heading 2 (Second Line):</span>
                  <span style={{ fontSize: 11, color: '#64748b' }}>Line 2 Text &amp; Color</span>
                </div>
                <input
                  type="text"
                  className="adm-input"
                  style={{ marginBottom: 12, fontWeight: 600 }}
                  value={heading2}
                  onChange={(e) => setHeading2(e.target.value)}
                  required
                />
                <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
                  <input
                    type="color"
                    value={isValidHex(color2) ? color2 : '#16a34a'}
                    onChange={(e) => setColor2(e.target.value.toUpperCase())}
                    style={{ width: 42, height: 38, border: '1px solid #cbd5e1', borderRadius: 8, cursor: 'pointer' }}
                  />
                  <input
                    type="text"
                    className="adm-input"
                    style={{ width: 105, fontFamily: 'monospace', fontWeight: 700 }}
                    maxLength={7}
                    value={color2}
                    onChange={(e) => {
                      let v = e.target.value.trim();
                      if (v && !v.startsWith('#')) v = `#${v}`;
                      setColor2(v.toUpperCase());
                    }}
                  />
                  <div style={{ display: 'flex', gap: 6, marginLeft: 'auto' }}>
                    {SWATCHES_2.map((c) => (
                      <div
                        key={c}
                        className="so-swatch-chip"
                        style={{ background: c }}
                        onClick={() => setColor2(c.toUpperCase())}
                        title={c}
                      />
                    ))}
                  </div>
                </div>
              </div>

              {/* Product Grid Layout */}
              <div className="so-field-group">
                <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 10, fontSize: 13.5, fontWeight: 700 }}>
                  <span>Product Grid Layout:</span>
                  <span style={{ fontSize: 11, color: '#64748b' }}>Customer Menu Design</span>
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
                  <label
                    className={`so-option-card ${productLayout === 'layout_1' ? 'active' : ''}`}
                    onClick={() => setProductLayout('layout_1')}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontWeight: 800, fontSize: 13.5 }}>
                      <FiList /> Layout 1 (Default)
                    </div>
                    <div style={{ fontSize: 12, color: '#64748b' }}>
                      Standard horizontal cards (Image left, details right).
                    </div>
                  </label>
                  <label
                    className={`so-option-card ${productLayout === 'layout_2' ? 'active' : ''}`}
                    onClick={() => setProductLayout('layout_2')}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontWeight: 800, fontSize: 13.5 }}>
                      <FiGrid /> Layout 2 (2-Grid)
                    </div>
                    <div style={{ fontSize: 12, color: '#64748b' }}>
                      Modern 2-column grid displaying 2 products in a row.
                    </div>
                  </label>
                </div>
              </div>

              {/* QR Order Type */}
              <div className="so-field-group" style={{ marginBottom: 0 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 6, marginBottom: 10, fontSize: 13.5, fontWeight: 700 }}>
                  <span>QR Order Type:</span>
                  <span className="adm-badge adm-badge-green">
                    {orderType === 1 ? 'Static QR (1)' : 'Dynamic QR (0 · Default)'}
                  </span>
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
                  <label
                    className={`so-option-card ${orderType === 0 ? 'active' : ''}`}
                    onClick={() => setOrderType(0)}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontWeight: 800, fontSize: 13.5 }}>
                      <FiRefreshCw /> Dynamic QR
                    </div>
                    <div style={{ fontSize: 12, color: '#64748b' }}>
                      Default (0). Unique session QR generated per Dine-In Table Cart.
                    </div>
                  </label>
                  <label
                    className={`so-option-card ${orderType === 1 ? 'active' : ''}`}
                    onClick={() => setOrderType(1)}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 8, fontWeight: 800, fontSize: 13.5 }}>
                      <FiGrid /> Static QR
                    </div>
                    <div style={{ fontSize: 12, color: '#64748b' }}>
                      Static (1). Permanent table QR codes shown in Admin Tables.
                    </div>
                  </label>
                </div>
              </div>
            </div>

            {/* Right: Mobile Live Preview */}
            <div className="so-phone-preview">
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16, paddingBottom: 10, borderBottom: '1px dashed #e2e8f0' }}>
                <span style={{ fontSize: 11, fontWeight: 800, color: '#64748b', textTransform: 'uppercase' }}>
                  Customer Mobile Preview
                </span>
                <span className="adm-badge adm-badge-green">Live Rendering</span>
              </div>

              <div style={{ marginBottom: 16, lineHeight: 1.15 }}>
                <span style={{ display: 'block', fontSize: 27, fontWeight: 800, color: isValidHex(color1) ? color1 : '#111827' }}>
                  {heading1 || 'Good Food,'}
                </span>
                <span style={{ display: 'block', fontSize: 27, fontWeight: 800, color: isValidHex(color2) ? color2 : '#16a34a' }}>
                  {heading2 || 'Great Mood'}
                </span>
              </div>

              <div style={{ background: '#f8fafc', border: '1.5px solid #e2e8f0', borderRadius: 999, padding: '10px 14px', display: 'flex', justifyContent: 'space-between', color: '#94a3b8', fontSize: 13, marginBottom: 14 }}>
                <span style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <FiSearch /> Search for food, cuisine…
                </span>
                <FiSliders />
              </div>

              <div style={{ background: '#eef8ea', border: '1px solid #d4ecd0', borderRadius: 16, padding: 14, marginBottom: 14 }}>
                <div style={{ fontSize: 10, fontWeight: 800, color: '#166534', textTransform: 'uppercase' }}>
                  Special Offer
                </div>
                <div style={{ fontSize: 18, fontWeight: 800, color: '#0f172a', marginTop: 2 }}>40% OFF</div>
                <div style={{ fontSize: 11, color: '#475569' }}>On your first order</div>
              </div>

              <div style={{ fontSize: 11, fontWeight: 800, color: '#64748b', textTransform: 'uppercase', marginBottom: 8 }}>
                Product Grid Preview ({productLayout === 'layout_2' ? 'Layout 2: 2-Grid' : 'Layout 1: List'})
              </div>

              {productLayout === 'layout_1' ? (
                <div style={{ display: 'flex', alignItems: 'center', gap: 10, border: '1.5px solid #e2e8f0', borderRadius: 12, padding: 10 }}>
                  <div style={{ width: 46, height: 46, background: '#f1f5f9', borderRadius: 8 }} />
                  <div style={{ flex: 1 }}>
                    <div style={{ fontSize: 12.5, fontWeight: 800 }}>Paneer Butter Masala</div>
                    <div style={{ fontSize: 11.5, fontWeight: 700, color: '#16a34a' }}>₹280.00</div>
                  </div>
                  <span className="adm-badge adm-badge-green">+ Add</span>
                </div>
              ) : (
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                  {[
                    { name: 'Paneer Masala', price: '₹280.00' },
                    { name: 'Biryani Feast', price: '₹350.00' },
                  ].map((it) => (
                    <div key={it.name} style={{ border: '1.5px solid #e2e8f0', borderRadius: 10, padding: 8 }}>
                      <div style={{ width: '100%', height: 44, background: '#f1f5f9', borderRadius: 6, marginBottom: 6 }} />
                      <div style={{ fontSize: 11.5, fontWeight: 800 }}>{it.name}</div>
                      <div style={{ display: 'flex', justifyContent: 'space-between', marginTop: 4 }}>
                        <span style={{ fontSize: 11, fontWeight: 700, color: '#16a34a' }}>{it.price}</span>
                        <span className="adm-badge adm-badge-green">+</span>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>

          <div className="so-config-actions">
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              onClick={() => {
                setHeading1('Good Food,');
                setColor1('#111827');
                setHeading2('Great Mood');
                setColor2('#16a34a');
                setProductLayout('layout_1');
                setOrderType(0);
                toast('Reset to default values. Click "Save Configuration" to persist.');
              }}
            >
              <FiRotateCcw /> Reset to Defaults
            </button>
            <button type="submit" className="adm-btn adm-btn-primary" disabled={savingConfig}>
              <FiSave /> {savingConfig ? 'Saving…' : 'Save Configuration'}
            </button>
          </div>
        </form>
      </section>

      {/* Recommended Products Config */}
      <section className="so-card">
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 16, flexWrap: 'wrap', gap: 10 }}>
          <div>
            <h2 style={{ margin: '0 0 4px', fontSize: 18, fontWeight: 800, display: 'flex', alignItems: 'center', gap: 8 }}>
              <FiTrendingUp color="#ea580c" /> Recommended Products (Last 3 Days&apos; Sales)
            </h2>
            <p style={{ margin: 0, fontSize: 13, color: '#64748b' }}>
              Automatically showcases the top 5 best-selling products from the last 3 days in customer cart.
            </p>
          </div>
          <span className={`adm-badge ${recEnabled ? 'adm-badge-green' : 'adm-badge-gray'}`}>
            {recEnabled ? 'Active (Live in Cart)' : 'Disabled (Default)'}
          </span>
        </div>

        <div className="so-field-group" style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 16 }}>
          <div>
            <div style={{ fontWeight: 800, fontSize: 14, color: '#0f172a' }}>Enable Recommended Products in Cart</div>
            <div style={{ fontSize: 12.5, color: '#64748b', marginTop: 3 }}>
              Calculates top 5 products by quantity sold over the last 3 days.
            </div>
          </div>
          <label className="adm-switch">
            <input type="checkbox" checked={recEnabled} onChange={(e) => setRecEnabled(e.target.checked)} />
            <span className="adm-switch-slider" />
          </label>
        </div>

        {!recEnabled ? (
          <div style={{ background: '#f8fafc', border: '1.5px solid #e2e8f0', borderRadius: 12, padding: 16, display: 'flex', gap: 10, color: '#475569' }}>
            <FiInfo style={{ marginTop: 2, flexShrink: 0 }} />
            <div style={{ fontSize: 13, lineHeight: 1.5 }}>
              <strong>Recommended Products are currently disabled.</strong> Turn on the toggle above and click Save to
              display recommendations in customer carts.
            </div>
          </div>
        ) : !recProducts.length ? (
          <div style={{ padding: 24, textAlign: 'center', color: '#64748b', border: '1px solid #e2e8f0', borderRadius: 12 }}>
            No sales recorded in the last 3 days. Top-selling products will appear here automatically.
          </div>
        ) : (
          <div className="so-rec-table-wrap">
            <table style={{ width: '100%', minWidth: 520, borderCollapse: 'collapse', fontSize: 13 }}>
              <thead>
                <tr style={{ background: '#f8fafc', borderBottom: '1px solid #e2e8f0', color: '#475569', fontSize: 11, textTransform: 'uppercase' }}>
                  <th style={{ padding: '12px 14px', textAlign: 'left' }}>Rank</th>
                  <th style={{ padding: '12px 14px', textAlign: 'left' }}>Product</th>
                  <th style={{ padding: '12px 14px', textAlign: 'left' }}>Category</th>
                  <th style={{ padding: '12px 14px', textAlign: 'left' }}>Price</th>
                  <th style={{ padding: '12px 14px', textAlign: 'right' }}>Sold (3 Days)</th>
                </tr>
              </thead>
              <tbody>
                {recProducts.map((p, idx) => (
                  <tr key={p.id || idx} style={{ borderBottom: '1px solid #f1f5f9' }}>
                    <td style={{ padding: '12px 14px', fontWeight: 800 }}>#{idx + 1}</td>
                    <td style={{ padding: '12px 14px' }}>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                        {p.image_url ? (
                          <img
                            src={p.image_url.startsWith('http') ? p.image_url : `${ADMIN_API_BASE}${p.image_url}`}
                            alt={p.name}
                            style={{ width: 34, height: 34, borderRadius: 8, objectFit: 'cover' }}
                          />
                        ) : null}
                        <strong>{p.name}</strong>
                      </div>
                    </td>
                    <td style={{ padding: '12px 14px', color: '#475569' }}>{p.category_name || '—'}</td>
                    <td style={{ padding: '12px 14px', fontWeight: 700, color: '#059669' }}>
                      ₹{(parseFloat(p.price) || 0).toFixed(2)}
                    </td>
                    <td style={{ padding: '12px 14px', textAlign: 'right' }}>
                      <span className="adm-badge adm-badge-gray">{p.total_sold_qty || 0} sold</span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        <div className="so-rec-submit" style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 16 }}>
          <button type="button" className="adm-btn adm-btn-primary" disabled={savingRec} onClick={handleSaveRec}>
            <FiSave /> {savingRec ? 'Saving…' : 'Save Recommended Products Setting'}
          </button>
        </div>
      </section>
    </div>
  );
}
