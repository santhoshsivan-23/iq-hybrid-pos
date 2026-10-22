import React, { useState, useEffect } from 'react';
import {
  Monitor,
  Plus,
  Search,
  Edit2,
  Trash2,
  Copy,
  Check,
  Printer,
  CheckCircle,
  XCircle,
} from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { terminalService } from '@/services/terminalService';
import { Terminal, TerminalType } from '@/types';
import { formatDateTime } from '@/shared/utils/formatters';
import TerminalModal from './TerminalModal';

import { useBusiness } from '@/shared/context/BusinessContext';

export const TerminalManagement: React.FC = () => {
  const { user } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const businessId = user?.business_id || contextBusinessId;

  const [terminals, setTerminals] = useState<Terminal[]>([]);
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);
  const [copiedCode, setCopiedCode] = useState<string | null>(null);

  const [editingTerminal, setEditingTerminal] = useState<Terminal | null>(null);
  const [isModalOpen, setIsModalOpen] = useState(false);

  const loadData = async () => {
    try {
      const list = await terminalService.getTerminals(businessId);
      setTerminals(list);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load terminals:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    // Real-time listener for terminals
    const unsub = terminalService.subscribeToTerminals((list) => {
      setTerminals(list);
      setLoading(false);
    }, businessId);

    // Periodic 60s heartbeat runner for first active primary terminal
    const heartbeatInterval = setInterval(() => {
      const primaryActive = terminals.find((t) => t.status === 'Active');
      if (primaryActive) {
        terminalService.sendTerminalHeartbeat(primaryActive.id, businessId).catch(() => {});
      }
    }, 60000);

    return () => {
      unsub();
      clearInterval(heartbeatInterval);
    };
  }, [businessId]);

  const handleSave = async (name: string, type: TerminalType) => {
    if (editingTerminal) {
      await terminalService.updateTerminal(editingTerminal.id, { terminal_name: name, terminal_type: type }, businessId);
    } else {
      await terminalService.addTerminal(name, type, user?.username || 'Admin', businessId);
    }
    await loadData();
  };

  const handleToggleStatus = async (terminal: Terminal) => {
    await terminalService.toggleTerminalStatus(terminal.id, terminal.status, businessId);
    await loadData();
  };

  const handleTogglePrintReceipt = async (terminal: Terminal) => {
    await terminalService.updatePrintReceipt(terminal.id, !terminal.print_receipt, businessId);
    await loadData();
  };

  const handleDelete = async (id: string) => {
    if (window.confirm('Are you sure you want to delete this terminal?')) {
      await terminalService.deleteTerminal(id, businessId);
      await loadData();
    }
  };

  const handleCopyCode = (code: string) => {
    navigator.clipboard.writeText(code);
    setCopiedCode(code);
    setTimeout(() => setCopiedCode(null), 2000);
  };

  const filtered = terminals.filter((t) => {
    if (!search.trim()) return true;
    const s = search.toLowerCase();
    return (
      t.terminal_name.toLowerCase().includes(s) ||
      t.terminal_code.includes(s)
    );
  });

  const activeCount = terminals.filter((t) => t.status === 'Active').length;
  const primaryCount = terminals.filter((t) => t.terminal_type === 'Primary').length;
  const subCount = terminals.filter((t) => t.terminal_type === 'Sub').length;

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Terminal Management</h1>
          <p className="admin-page-subtitle">
            Configure POS hardware terminals, activation codes, and receipt printing preferences.
          </p>
        </div>

        <button
          onClick={() => {
            setEditingTerminal(null);
            setIsModalOpen(true);
          }}
          className="admin-btn admin-btn-primary"
        >
          <Plus size={16} />
          <span>Add New Terminal</span>
        </button>
      </div>

      {/* Stats Row */}
      <div className="admin-stat-row">
        <div className="admin-stat-card">
          <span className="admin-stat-label">Total Devices</span>
          <span className="admin-stat-value">{terminals.length}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Active Terminals</span>
          <span className="admin-stat-value" style={{ color: '#059669' }}>{activeCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Primary Registers</span>
          <span className="admin-stat-value" style={{ color: '#2563eb' }}>{primaryCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Sub / Waiter Tablets</span>
          <span className="admin-stat-value">{subCount}</span>
        </div>
      </div>

      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Monitor size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">Registered Terminals ({terminals.length})</h2>
          </div>

          <div style={{ position: 'relative', width: '220px' }}>
            <Search size={15} style={{ position: 'absolute', left: '10px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
            <input
              type="text"
              placeholder="Search terminal…"
              className="admin-input"
              style={{ paddingLeft: '32px', fontSize: '12.5px' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        <div className="admin-table-responsive">
          <table className="admin-table">
            <thead>
              <tr>
                <th>Terminal Name</th>
                <th>Activation Code</th>
                <th>Role / Type</th>
                <th>Status</th>
                <th>Auto-Print Receipt</th>
                <th>Created</th>
                <th style={{ textAlign: 'right' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={7} style={{ textAlign: 'center', padding: '40px' }}>
                    <div className="spinner-primary"></div>
                  </td>
                </tr>
              ) : filtered.length === 0 ? (
                <tr>
                  <td colSpan={7} style={{ textAlign: 'center', padding: '40px', color: 'var(--text-muted)' }}>
                    No terminals configured yet. Click 'Add New Terminal' to register POS hardware.
                  </td>
                </tr>
              ) : (
                filtered.map((term) => (
                  <tr key={term.id}>
                    <td>
                      <div style={{ fontWeight: 700, color: 'var(--text-main)', fontSize: '14px' }}>
                        {term.terminal_name}
                      </div>
                      <div style={{ fontSize: '11.5px', color: 'var(--text-muted)' }}>
                        Added by {term.created_by_username || 'Admin'}
                      </div>
                    </td>
                    <td>
                      <div style={{ display: 'inline-flex', alignItems: 'center', gap: '6px' }}>
                        <span className="code-chip" style={{ fontSize: '13px', letterSpacing: '1px' }}>
                          {term.terminal_code}
                        </span>
                        <button
                          onClick={() => handleCopyCode(term.terminal_code)}
                          style={{ background: 'none', border: 'none', cursor: 'pointer', color: 'var(--text-muted)' }}
                          title="Copy terminal code"
                        >
                          {copiedCode === term.terminal_code ? <Check size={14} style={{ color: '#10b981' }} /> : <Copy size={14} />}
                        </button>
                      </div>
                    </td>
                    <td>
                      <span className={`badge-pill badge-${term.terminal_type === 'Primary' ? 'primary' : 'neutral'}`}>
                        {term.terminal_type}
                      </span>
                    </td>
                    <td>
                      <div style={{ display: 'flex', flexDirection: 'column', gap: '4px' }}>
                        <button
                          onClick={() => handleToggleStatus(term)}
                          className={`badge-pill badge-${term.status === 'Active' ? 'success' : 'neutral'}`}
                          style={{ border: 'none', cursor: 'pointer', width: 'fit-content' }}
                          title="Click to toggle status"
                        >
                          {term.status === 'Active' ? 'Active' : 'Inactive'}
                        </button>
                        
                        <div style={{ display: 'flex', alignItems: 'center', gap: '6px', fontSize: '11px', marginTop: '2px' }}>
                          <span
                            style={{
                              width: '7px',
                              height: '7px',
                              borderRadius: '50%',
                              background: terminalService.isTerminalOnline(term) ? '#10b981' : term.status === 'Active' ? '#f59e0b' : '#94a3b8',
                              boxShadow: terminalService.isTerminalOnline(term) ? '0 0 0 2px rgba(16, 185, 129, 0.25)' : 'none',
                            }}
                          />
                          <span style={{ fontWeight: 600, color: terminalService.isTerminalOnline(term) ? '#059669' : 'var(--text-muted)' }}>
                            {terminalService.isTerminalOnline(term) ? 'Online (Active)' : term.status === 'Active' ? 'Standby' : 'Offline'}
                          </span>
                        </div>
                      </div>
                    </td>
                    <td>
                      <button
                        onClick={() => handleTogglePrintReceipt(term)}
                        className={`admin-btn admin-btn-sm ${term.print_receipt ? 'admin-btn-secondary' : 'admin-btn-secondary'}`}
                        style={{ fontSize: '12px', gap: '5px' }}
                      >
                        <Printer size={13} style={{ color: term.print_receipt ? '#10b981' : '#94a3b8' }} />
                        <span>{term.print_receipt ? 'Enabled' : 'Disabled'}</span>
                      </button>
                    </td>
                    <td>{formatDateTime(term.created_at)}</td>
                    <td style={{ textAlign: 'right' }}>
                      <div style={{ display: 'inline-flex', gap: '6px' }}>
                        <button
                          onClick={() => {
                            setEditingTerminal(term);
                            setIsModalOpen(true);
                          }}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          title="Edit terminal"
                        >
                          <Edit2 size={13} />
                        </button>
                        <button
                          onClick={() => handleDelete(term.id)}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          style={{ color: '#ef4444' }}
                          title="Delete terminal"
                        >
                          <Trash2 size={13} />
                        </button>
                      </div>
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>

      <TerminalModal
        terminal={editingTerminal}
        isOpen={isModalOpen}
        onClose={() => setIsModalOpen(false)}
        onSave={handleSave}
      />
    </div>
  );
};

export default TerminalManagement;
