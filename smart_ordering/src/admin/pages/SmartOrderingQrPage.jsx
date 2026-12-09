import React, { useEffect, useState } from 'react';
import { FiCheck, FiCopy, FiDownload, FiExternalLink, FiInfo, FiPrinter, FiSmartphone } from 'react-icons/fi';
import { MdQrCode2 } from 'react-icons/md';
import { AdminApi, useAdminLocation } from '../adminApi';
import { useAdminFeedback } from '../adminUi';
import './SmartOrderingPages.css';

export default function SmartOrderingQrPage({ user, businessId }) {
  const { toast } = useAdminFeedback();
  const { version: locVersion, writeLocationId } = useAdminLocation();
  const [mode, setMode] = useState('signup');
  const [loading, setLoading] = useState(true);
  const [qrData, setQrData] = useState(null);
  const [businessName, setBusinessName] = useState(user?.company_name || 'Restaurant');
  const [copied, setCopied] = useState(false);

  const loadQR = async (targetMode) => {
    setLoading(true);
    try {
      const bizQuery = businessId ? `&business_id=${encodeURIComponent(businessId)}` : '';
      const res = await AdminApi.get(
        `/api/smart-order/qr?mode=${encodeURIComponent(targetMode)}${bizQuery}`,
        writeLocationId ? { locationId: writeLocationId } : undefined
      );
      setQrData(res);
      if (res.business_name) setBusinessName(res.business_name);
    } catch (err) {
      toast(err.message || 'Failed to load Smart Ordering QR code', 'error');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadQR(mode);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, businessId, locVersion]);

  const isTakeaway = mode === 'takeaway';

  return (
    <div className="so-page">
      <header className="so-head">
        <div className="so-head-left">
          <div className="so-head-icon">
            <MdQrCode2 />
          </div>
          <div>
            <h1>Generate QR</h1>
            <p>Generate and manage QR codes for Customer Sign Up and Takeaway Ordering.</p>
          </div>
        </div>
      </header>

      <div className="so-hero-card">
        <div>
          <span className="so-biz-tag">Business Name</span>
          <h2 style={{ margin: '0 0 4px', fontSize: 25, fontWeight: 800, color: '#111827' }}>{businessName}</h2>
          <p style={{ margin: 0, fontSize: 13.5, color: '#64748b' }}>
            Customer self-service ordering links and printable QR code placards
          </p>
        </div>
        <span
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 6,
            background: '#dcfce7',
            color: '#15803d',
            fontWeight: 700,
            padding: '7px 14px',
            borderRadius: 10,
            border: '1px solid #86efac',
            fontSize: 13,
          }}
        >
          <FiSmartphone /> Smart Ordering Active
        </span>
      </div>

      <div className="so-qr-grid">
        {/* Left: Mode Selector */}
        <section className="so-card">
          <label className="adm-label" htmlFor="so-mode-select">
            Select Customer Ordering Flow Mode
          </label>
          <select
            id="so-mode-select"
            className="adm-select"
            style={{ fontWeight: 700, fontSize: 15, padding: '12px 14px' }}
            value={mode}
            onChange={(e) => setMode(e.target.value)}
          >
            <option value="signup">Sign Up Flow (Customer Account Registration)</option>
            <option value="takeaway">Takeaway Flow (Direct Order &amp; Card Pay)</option>
          </select>

          <div className="so-info-callout">
            <div style={{ display: 'flex', alignItems: 'center', gap: 7, fontWeight: 700, fontSize: 13, color: '#334155', marginBottom: 6 }}>
              <FiInfo />
              <span>{isTakeaway ? 'TAKEAWAY FLOW' : 'SIGN UP FLOW'}</span>
            </div>
            <p style={{ margin: 0, fontSize: 13, color: '#64748b', lineHeight: 1.55 }}>
              {isTakeaway
                ? 'Customers scan this QR code to access the Takeaway ordering screen, select products, customize items, and complete card payment directly without kitchen queue delays.'
                : 'Customers scan this QR code to access the Smart Ordering Sign-Up page, create their personal account credentials, and seamlessly transition into ordering.'}
            </p>
          </div>

          <div className="adm-field" style={{ marginTop: 18, marginBottom: 0 }}>
            <label className="adm-label">Target Customer URL</label>
            <div className="so-url-row" style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
              <input
                type="text"
                className="adm-input"
                style={{ flex: 1, fontFamily: 'monospace', fontSize: 12.5, background: '#f8fafc' }}
                readOnly
                value={loading ? 'Generating QR code…' : qrData?.qr_url || ''}
              />
              <button
                type="button"
                className="adm-btn adm-btn-secondary adm-btn-sm"
                onClick={() => {
                  if (!qrData?.qr_url) return;
                  navigator.clipboard.writeText(qrData.qr_url).then(() => {
                    setCopied(true);
                    toast('Smart Ordering URL copied to clipboard.', 'success');
                    setTimeout(() => setCopied(false), 1800);
                  });
                }}
              >
                {copied ? <FiCheck /> : <FiCopy />} {copied ? 'Copied!' : 'Copy'}
              </button>
              <button
                type="button"
                className="adm-btn adm-btn-secondary adm-btn-sm"
                onClick={() => {
                  if (qrData?.qr_url) window.open(qrData.qr_url, '_blank');
                }}
              >
                <FiExternalLink /> Open
              </button>
            </div>
          </div>
        </section>

        {/* Right: Placard Preview */}
        <section className="so-card" style={{ display: 'flex', flexDirection: 'column', alignItems: 'center' }}>
          <div className="so-placard">
            <div style={{ fontSize: 12, fontWeight: 800, color: '#16a34a', textTransform: 'uppercase', letterSpacing: 1 }}>
              IQ Smart Ordering
            </div>
            <h3 style={{ margin: '4px 0 6px', fontSize: 21, fontWeight: 800, color: '#0f172a' }}>{businessName}</h3>
            <span
              style={{
                fontSize: 11.5,
                fontWeight: 700,
                color: '#065f46',
                background: '#ecfdf5',
                border: '1px solid #a7f3d0',
                padding: '3px 12px',
                borderRadius: 999,
              }}
            >
              {isTakeaway ? 'Takeaway · Order & Pay via Card' : 'Sign Up · Customer Registration'}
            </span>

            <div className="so-qr-img-wrap">
              {qrData?.qr_data_url ? (
                <img
                  src={qrData.qr_data_url}
                  alt="Smart Ordering QR"
                  style={{ opacity: loading ? 0.35 : 1 }}
                />
              ) : (
                <span style={{ color: '#94a3b8', fontSize: 13 }}>Generating…</span>
              )}
            </div>

            <div style={{ fontSize: 13, fontWeight: 700, color: '#334155' }}>Scan with your phone camera</div>
            <div style={{ fontSize: 11.5, color: '#64748b', marginTop: 2 }}>No app download required</div>
          </div>

          <div className="so-qr-actions" style={{ display: 'flex', gap: 10, width: '100%', maxWidth: 350 }}>
            <button
              type="button"
              className="adm-btn adm-btn-secondary"
              style={{ flex: 1 }}
              disabled={!qrData?.qr_data_url}
              onClick={() => {
                if (!qrData?.qr_data_url) return;
                const safeName = (businessName || 'Restaurant').replace(/[^a-zA-Z0-9]/g, '-');
                const safeMode = (qrData.mode || 'Smart-Ordering').replace(/\s+/g, '-');
                const a = document.createElement('a');
                a.href = qrData.qr_data_url;
                a.download = `${safeName}-${safeMode}-QR.png`;
                document.body.appendChild(a);
                a.click();
                document.body.removeChild(a);
                toast('QR Code PNG downloaded.', 'success');
              }}
            >
              <FiDownload /> Download PNG
            </button>
            <button type="button" className="adm-btn adm-btn-primary" style={{ flex: 1 }} onClick={() => window.print()}>
              <FiPrinter /> Print Placard
            </button>
          </div>
        </section>
      </div>
    </div>
  );
}
