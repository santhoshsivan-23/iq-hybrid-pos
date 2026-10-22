import React from 'react';
import { Lock, Info } from 'lucide-react';

interface TableReservedViewProps {
  tableNameDisplay: string;
}

export const TableReservedView: React.FC<TableReservedViewProps> = ({ tableNameDisplay }) => {
  return (
    <div className="table-status-hero-card animate-fade-in" style={{ maxWidth: '440px', margin: '32px auto 24px' }}>
      <div
        className="table-status-icon-lg"
        style={{
          background: '#eff6ff',
          color: '#2563eb',
          borderColor: '#bfdbfe',
          borderWidth: '2px',
          borderStyle: 'solid',
          display: 'grid',
          placeItems: 'center',
        }}
      >
        <Lock size={32} />
      </div>

      <div
        style={{
          display: 'inline-flex',
          alignItems: 'center',
          gap: '6px',
          padding: '4px 12px',
          borderRadius: '999px',
          background: '#eff6ff',
          color: '#1d4ed8',
          border: '1px solid #bfdbfe',
          fontSize: '12px',
          fontWeight: 700,
          marginTop: '16px',
          textTransform: 'uppercase',
          letterSpacing: '0.5px',
        }}
      >
        <span style={{ width: '7px', height: '7px', borderRadius: '50%', background: '#2563eb' }}></span>
        Reserved Table
      </div>

      <h2 className="table-status-title-lg" style={{ fontSize: '22px', marginTop: '12px' }}>
        {tableNameDisplay} is currently Reserved.
      </h2>

      <p className="table-status-desc-lg" style={{ fontSize: '14px', color: '#6b7280', marginTop: '8px', lineHeight: '1.5' }}>
        This table is reserved. Self-ordering is currently disabled for this table.
        <br />
        Please contact our restaurant staff for seating or assistance.
      </p>

      <div
        style={{
          marginTop: '24px',
          padding: '14px 16px',
          background: '#f8fafc',
          borderRadius: '12px',
          border: '1px solid #e2e8f0',
          fontSize: '12.5px',
          color: '#64748b',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          gap: '8px',
        }}
      >
        <Info size={16} />
        <span>Orders for reserved tables are placed by restaurant staff.</span>
      </div>
    </div>
  );
};

export default TableReservedView;
