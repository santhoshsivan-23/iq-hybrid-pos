import React, { useState } from 'react';

export default function TablePickerModal({
  tableId,
  tableNameDisplay,
  onSelectTable,
  onClose,
}) {
  const [manualInput, setManualInput] = useState('');

  return (
    <div className="table-picker-card animate-fade-in">
      <h3 style={{ fontSize: '16px', fontWeight: 800, color: 'var(--text-main)' }}>
        Scan or Select Table
      </h3>
      <p style={{ fontSize: '12px', color: 'var(--text-muted)', marginTop: '4px' }}>
        Detected Table ID: <strong>#{tableId}</strong> ({tableNameDisplay})
      </p>

      <div className="table-chips">
        {[1, 2, 3, 4, 9, 101, 102].map((id) => (
          <button
            key={id}
            className={`table-chip ${String(tableId) === String(id) ? 'active' : ''}`}
            onClick={() => onSelectTable(id)}
          >
            Table {id}
          </button>
        ))}
      </div>

      <div style={{ display: 'flex', gap: '8px', maxWidth: '280px', margin: '0 auto' }}>
        <input
          type="number"
          placeholder="Enter Table ID…"
          className="form-input"
          style={{ padding: '8px 12px', fontSize: '13px' }}
          value={manualInput}
          onChange={(e) => setManualInput(e.target.value)}
        />
        <button
          className="submit-btn"
          style={{ padding: '8px 16px', width: 'auto', fontSize: '13px' }}
          onClick={() => {
            if (manualInput.trim()) {
              onSelectTable(manualInput.trim());
              setManualInput('');
            }
          }}
        >
          Set Table
        </button>
      </div>
    </div>
  );
}
