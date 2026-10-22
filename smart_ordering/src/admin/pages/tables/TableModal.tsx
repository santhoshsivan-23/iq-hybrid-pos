import React, { useState, useEffect } from 'react';
import { X } from 'lucide-react';
import { Table, Floor, TableStatus } from '@/types';

interface TableModalProps {
  table: Table | null; // null for new, table for edit
  floors: Floor[];
  isOpen: boolean;
  onClose: () => void;
  onSave: (data: Partial<Table>) => Promise<void>;
}

export const TableModal: React.FC<TableModalProps> = ({
  table,
  floors,
  isOpen,
  onClose,
  onSave,
}) => {
  const [tableNumber, setTableNumber] = useState('');
  const [floorId, setFloorId] = useState('');
  const [seatingCapacity, setSeatingCapacity] = useState('4');
  const [status, setStatus] = useState<TableStatus>('Available');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    if (table) {
      setTableNumber(table.table_number || '');
      setFloorId(table.floor_id || (floors[0]?.id || ''));
      setSeatingCapacity(String(table.seating_capacity || 4));
      setStatus(table.status || 'Available');
    } else {
      setTableNumber('');
      setFloorId(floors[0]?.id || '');
      setSeatingCapacity('4');
      setStatus('Available');
    }
    setError('');
  }, [table, floors, isOpen]);

  if (!isOpen) return null;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!tableNumber.trim()) {
      setError('Table number or name is required.');
      return;
    }

    setLoading(true);
    setError('');

    const selectedFloor = floors.find((f) => f.id === floorId);

    try {
      await onSave({
        table_number: tableNumber.trim(),
        floor_id: floorId,
        floor_name: selectedFloor?.name || 'Main Hall',
        seating_capacity: Number(seatingCapacity) || 4,
        status: status,
      });
      onClose();
    } catch (err: any) {
      setError(err.message || 'Failed to save table.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div className="admin-modal" onClick={(e) => e.stopPropagation()}>
        <div className="admin-modal-head">
          <h3 className="admin-modal-title">
            {table ? `Edit Table ${table.table_number}` : 'Add New Dining Table'}
          </h3>
          <button className="admin-modal-close" onClick={onClose}>
            <X size={20} />
          </button>
        </div>

        <form onSubmit={handleSubmit}>
          <div className="admin-modal-body">
            {error && (
              <div style={{ background: '#fef2f2', border: '1px solid #fecaca', color: '#b91c1c', padding: '10px 14px', borderRadius: '8px', fontSize: '13px' }}>
                {error}
              </div>
            )}

            <div className="admin-form-group">
              <label className="admin-label">Table Number / Label *</label>
              <input
                type="text"
                required
                placeholder="e.g. 12 or T-04"
                className="admin-input"
                value={tableNumber}
                onChange={(e) => setTableNumber(e.target.value)}
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Dining Floor</label>
              <select
                className="admin-select"
                value={floorId}
                onChange={(e) => setFloorId(e.target.value)}
              >
                {floors.map((f) => (
                  <option key={f.id} value={f.id}>
                    {f.name}
                  </option>
                ))}
              </select>
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Seating Capacity</label>
              <input
                type="number"
                min="1"
                max="50"
                className="admin-input"
                value={seatingCapacity}
                onChange={(e) => setSeatingCapacity(e.target.value)}
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Current Status</label>
              <select
                className="admin-select"
                value={status}
                onChange={(e) => setStatus(e.target.value as TableStatus)}
              >
                <option value="Available">Available</option>
                <option value="Occupied">Occupied</option>
                <option value="Reserved">Reserved</option>
              </select>
            </div>
          </div>

          <div className="admin-modal-foot">
            <button type="button" onClick={onClose} className="admin-btn admin-btn-secondary">
              Cancel
            </button>
            <button type="submit" disabled={loading} className="admin-btn admin-btn-primary">
              {loading ? 'Saving…' : 'Save Table'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default TableModal;
