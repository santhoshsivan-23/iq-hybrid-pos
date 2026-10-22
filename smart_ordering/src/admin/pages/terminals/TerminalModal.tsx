import React, { useState, useEffect } from 'react';
import { X, Info } from 'lucide-react';
import { Terminal, TerminalType } from '@/types';

interface TerminalModalProps {
  terminal: Terminal | null;
  isOpen: boolean;
  onClose: () => void;
  onSave: (name: string, type: TerminalType) => Promise<void>;
}

export const TerminalModal: React.FC<TerminalModalProps> = ({
  terminal,
  isOpen,
  onClose,
  onSave,
}) => {
  const [name, setName] = useState('');
  const [type, setType] = useState<TerminalType>('Sub');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    if (terminal) {
      setName(terminal.terminal_name || '');
      setType(terminal.terminal_type || 'Sub');
    } else {
      setName('');
      setType('Sub');
    }
    setError('');
  }, [terminal, isOpen]);

  if (!isOpen) return null;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim()) {
      setError('Terminal name is required.');
      return;
    }

    setLoading(true);
    setError('');

    try {
      await onSave(name.trim(), type);
      onClose();
    } catch (err: any) {
      setError(err.message || 'Failed to save terminal.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div className="admin-modal" onClick={(e) => e.stopPropagation()}>
        <div className="admin-modal-head">
          <h3 className="admin-modal-title">
            {terminal ? `Edit Terminal · ${terminal.terminal_name}` : 'Add New POS Terminal'}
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
              <label className="admin-label">Terminal Name *</label>
              <input
                type="text"
                required
                placeholder="e.g. Counter 1, Kitchen Bar Tablet, Waiter Tablet"
                className="admin-input"
                value={name}
                onChange={(e) => setName(e.target.value)}
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-label">Terminal Role / Type</label>
              <select
                className="admin-select"
                value={type}
                onChange={(e) => setType(e.target.value as TerminalType)}
              >
                <option value="Sub">Sub Terminal (Order Entry / Waiter Tablet)</option>
                <option value="Primary">Primary Terminal (Main Cashier / Receipt Server)</option>
              </select>
            </div>

            <div style={{
              background: '#f8fafc',
              border: '1px solid var(--border)',
              borderRadius: '8px',
              padding: '12px 14px',
              display: 'flex',
              alignItems: 'flex-start',
              gap: '10px',
              fontSize: '12.5px',
              color: 'var(--text-muted)',
              lineHeight: 1.45,
            }}>
              <Info size={18} style={{ color: 'var(--primary)', flexShrink: 0, marginTop: '2px' }} />
              <div>
                <strong>Primary:</strong> Manages store offline sync, master kitchen ticket queue, and cash drawer.<br />
                <strong>Sub:</strong> Handheld devices used by waitstaff to take table orders.
              </div>
            </div>
          </div>

          <div className="admin-modal-foot">
            <button type="button" onClick={onClose} className="admin-btn admin-btn-secondary">
              Cancel
            </button>
            <button type="submit" disabled={loading} className="admin-btn admin-btn-primary">
              {loading ? 'Saving…' : 'Save Terminal'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default TerminalModal;
