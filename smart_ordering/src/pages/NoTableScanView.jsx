import React from 'react';

export default function NoTableScanView() {
  return (
    <div className="table-status-hero-card animate-fade-in" style={{ maxWidth: '440px', margin: '32px auto 24px' }}>
      <div className="qr-scan-hero-icon-bubble">
        <svg
          width="48"
          height="48"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.8"
          strokeLinecap="round"
          strokeLinejoin="round"
          style={{ color: 'var(--primary, #3db83a)' }}
        >
          <rect x="3" y="3" width="7" height="7" rx="1.5" />
          <rect x="14" y="3" width="7" height="7" rx="1.5" />
          <rect x="3" y="14" width="7" height="7" rx="1.5" />
          <path d="M14 14h3v3h-3z" />
          <path d="M20 14v3h-3" />
          <path d="M14 20h3" />
          <path d="M20 20h.01" />
        </svg>
      </div>

      <h2 className="table-status-title-lg" style={{ fontSize: '20px', lineHeight: '1.35', marginTop: '12px' }}>
        Please scan the table QR code to proceed with ordering.
      </h2>

      <p className="table-status-desc-lg" style={{ fontSize: '13.5px', color: 'var(--text-muted, #6b7280)', marginTop: '8px', lineHeight: '1.5' }}>
        Each dining table is equipped with a dedicated QR placard. Scan the QR code located directly on your table to browse the menu and start your order.
      </p>

      <div className="scan-steps-card" style={{ marginTop: '24px', textAlign: 'left', background: 'var(--surface-subtle, #f9fafb)', borderRadius: '14px', padding: '16px 18px', border: '1px solid var(--border-color, #e5e7eb)' }}>
        <div style={{ fontSize: '12px', fontWeight: '700', textTransform: 'uppercase', letterSpacing: '0.6px', color: 'var(--text-muted, #6b7280)', marginBottom: '12px' }}>
          How to order at your table:
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <div style={{ width: '26px', height: '26px', borderRadius: '50%', background: 'var(--primary-light, #eff9ef)', color: 'var(--primary-dark, #2a8328)', display: 'grid', placeItems: 'center', fontWeight: '800', fontSize: '12px', flexShrink: 0 }}>
              1
            </div>
            <span style={{ fontSize: '13px', fontWeight: '600', color: 'var(--text-primary, #1c1c1e)' }}>
              Locate the QR code placard on your table
            </span>
          </div>

          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <div style={{ width: '26px', height: '26px', borderRadius: '50%', background: 'var(--primary-light, #eff9ef)', color: 'var(--primary-dark, #2a8328)', display: 'grid', placeItems: 'center', fontWeight: '800', fontSize: '12px', flexShrink: 0 }}>
              2
            </div>
            <span style={{ fontSize: '13px', fontWeight: '600', color: 'var(--text-primary, #1c1c1e)' }}>
              Open your phone camera & scan the code
            </span>
          </div>

          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <div style={{ width: '26px', height: '26px', borderRadius: '50%', background: 'var(--primary-light, #eff9ef)', color: 'var(--primary-dark, #2a8328)', display: 'grid', placeItems: 'center', fontWeight: '800', fontSize: '12px', flexShrink: 0 }}>
              3
            </div>
            <span style={{ fontSize: '13px', fontWeight: '600', color: 'var(--text-primary, #1c1c1e)' }}>
              Explore the menu & send orders to kitchen
            </span>
          </div>
        </div>
      </div>
    </div>
  );
}
