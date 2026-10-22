import React, { useRef, useState } from 'react';
import { QRCodeCanvas } from 'qrcode.react';
import { Copy, Download, Printer, Check, X } from 'lucide-react';
import { Table } from '@/types';
import { tableService } from '@/services/tableService';

interface QRCodeModalProps {
  table: Table | null;
  businessId?: string;
  onClose: () => void;
}

export const QRCodeModal: React.FC<QRCodeModalProps> = ({ table, businessId = '100', onClose }) => {
  const qrRef = useRef<HTMLDivElement>(null);
  const [copied, setCopied] = useState(false);

  if (!table) return null;

  const qrUrl = tableService.getTableOrderingUrl(table.id, businessId);

  const handleCopy = () => {
    navigator.clipboard.writeText(qrUrl);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  };

  const handleDownload = () => {
    if (!qrRef.current) return;
    const canvas = qrRef.current.querySelector('canvas');
    if (!canvas) return;

    const link = document.createElement('a');
    link.download = `Table_${table.table_number}_QR.png`;
    link.href = canvas.toDataURL('image/png');
    link.click();
  };

  const handlePrint = () => {
    const printWindow = window.open('', '_blank', 'width=600,height=700');
    if (!printWindow || !qrRef.current) return;

    const canvas = qrRef.current.querySelector('canvas');
    const imgData = canvas ? canvas.toDataURL('image/png') : '';

    printWindow.document.write(`
      <!DOCTYPE html>
      <html>
        <head>
          <title>Table ${table.table_number} · Dining QR</title>
          <style>
            body { font-family: -apple-system, sans-serif; text-align: center; padding: 40px; margin: 0; }
            .card { border: 2px dashed #000; border-radius: 20px; padding: 40px; max-width: 400px; margin: 0 auto; }
            h1 { font-size: 28px; margin: 0 0 8px; }
            p { font-size: 14px; color: #555; margin: 0 0 24px; }
            img { width: 220px; height: 220px; margin: 0 auto 20px; }
            .hint { font-size: 13px; font-weight: bold; color: #10b981; }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>Table ${table.table_number}</h1>
            <p>Scan with your phone to view menu and order</p>
            <img src="${imgData}" />
            <div class="hint">IQ Smart Ordering</div>
          </div>
          <script>
            window.onload = function() { window.print(); window.close(); }
          </script>
        </body>
      </html>
    `);
    printWindow.document.close();
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div className="admin-modal" onClick={(e) => e.stopPropagation()}>
        <div className="admin-modal-head">
          <h3 className="admin-modal-title">Table {table.table_number} · Smart Ordering QR</h3>
          <button className="admin-modal-close" onClick={onClose}>
            <X size={20} />
          </button>
        </div>

        <div className="admin-modal-body" style={{ alignItems: 'center', textAlign: 'center' }}>
          <p style={{ fontSize: '13px', color: 'var(--text-muted)' }}>
            Customers scan this QR code with their mobile phone camera to browse the menu and order directly to Table {table.table_number}.
          </p>

          <div
            ref={qrRef}
            style={{
              padding: '16px',
              background: '#ffffff',
              borderRadius: '16px',
              border: '2px solid var(--border)',
              boxShadow: 'var(--shadow-sm)',
              margin: '10px 0',
            }}
          >
            <QRCodeCanvas
              value={qrUrl}
              size={210}
              level="H"
              includeMargin={true}
            />
          </div>

          <div style={{ width: '100%', position: 'relative' }}>
            <input
              type="text"
              readOnly
              value={qrUrl}
              className="admin-input"
              style={{ fontSize: '12px', paddingRight: '80px', background: '#f8fafc' }}
            />
            <button
              onClick={handleCopy}
              className="admin-btn admin-btn-secondary admin-btn-sm"
              style={{ position: 'absolute', right: '4px', top: '50%', transform: 'translateY(-50%)' }}
            >
              {copied ? <Check size={13} style={{ color: 'var(--primary)' }} /> : <Copy size={13} />}
              <span>{copied ? 'Copied' : 'Copy'}</span>
            </button>
          </div>
        </div>

        <div className="admin-modal-foot">
          <button onClick={handleDownload} className="admin-btn admin-btn-secondary">
            <Download size={15} />
            <span>Download PNG</span>
          </button>
          <button onClick={handlePrint} className="admin-btn admin-btn-primary">
            <Printer size={15} />
            <span>Print QR Card</span>
          </button>
        </div>
      </div>
    </div>
  );
};

export default QRCodeModal;
