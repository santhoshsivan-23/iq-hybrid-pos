import React from 'react';
import { HiOutlineQrCode, HiOutlineExclamationTriangle } from 'react-icons/hi2';

export default function QrExpiredView({
  message = 'QR Code Expired. Please Scan a New QR Code.',
}) {
  return (
    <div
      className="table-status-hero-card animate-fade-in"
      style={{ maxWidth: '440px', margin: '32px auto 24px' }}
    >
      <div
        className="table-status-icon-lg"
        style={{
          background: '#fef2f2',
          color: '#dc2626',
          border: '3px solid #fecaca',
        }}
      >
        <HiOutlineQrCode size={40} />
      </div>

      <div
        style={{
          display: 'inline-flex',
          alignItems: 'center',
          gap: '6px',
          padding: '4px 12px',
          borderRadius: '999px',
          background: '#fef2f2',
          color: '#b91c1c',
          border: '1px solid #fecaca',
          fontSize: '12px',
          fontWeight: '700',
          marginTop: '4px',
          marginBottom: '8px',
          textTransform: 'uppercase',
          letterSpacing: '0.5px',
        }}
      >
        <HiOutlineExclamationTriangle size={14} />
        <span>Session Ended</span>
      </div>

      <h2
        className="table-status-title-lg"
        style={{ fontSize: '21px', lineHeight: '1.35', marginTop: '8px', color: '#991b1b' }}
      >
        {message}
      </h2>

      <p
        className="table-status-desc-lg"
        style={{
          fontSize: '14px',
          color: 'var(--text-muted, #6b7280)',
          marginTop: '10px',
          lineHeight: '1.5',
        }}
      >
        This dining table QR code is no longer active because the previous order has already been completed.
      </p>

      <div
        style={{
          marginTop: '22px',
          padding: '14px 16px',
          background: '#f8fafc',
          borderRadius: '12px',
          border: '1px solid #e2e8f0',
          fontSize: '13px',
          fontWeight: '600',
          color: '#475569',
          lineHeight: '1.45',
        }}
      >
        Please request a newly printed QR code from your server and scan it to start a new order.
      </div>
    </div>
  );
}
