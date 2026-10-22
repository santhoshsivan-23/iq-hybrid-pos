import React, { useState, useEffect } from 'react';
import {
  Plus,
  QrCode,
  Edit2,
  Trash2,
  Users,
  Search,
  CheckCircle2,
  Clock,
  AlertCircle,
  X,
} from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { tableService } from '@/services/tableService';
import { Table, Floor, TableStatus } from '@/types';
import TableModal from './TableModal';
import QRCodeModal from './QRCodeModal';

import { useBusiness } from '@/shared/context/BusinessContext';

export const TablesManagement: React.FC = () => {
  const { user } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const businessId = user?.business_id || contextBusinessId;

  const [floors, setFloors] = useState<Floor[]>([]);
  const [tables, setTables] = useState<Table[]>([]);
  const [selectedFloorId, setSelectedFloorId] = useState<string>('all');
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);

  // Modals state
  const [editingTable, setEditingTable] = useState<Table | null>(null);
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [qrModalTable, setQrModalTable] = useState<Table | null>(null);
  const [isFloorModalOpen, setIsFloorModalOpen] = useState(false);
  const [newFloorName, setNewFloorName] = useState('');
  const [isCreatingFloor, setIsCreatingFloor] = useState(false);
  const [floorError, setFloorError] = useState('');

  const loadData = async () => {
    try {
      const [fetchedFloors, fetchedTables] = await Promise.all([
        tableService.getFloors(businessId).catch(() => []),
        tableService.getTables('all', businessId).catch(() => []),
      ]);

      // Seed default floors if none exist
      if (fetchedFloors.length === 0) {
        const defaultFloor = await tableService.addFloor('Main Dining Hall', 1, businessId);
        setFloors([defaultFloor]);
      } else {
        setFloors(fetchedFloors);
      }

      setTables(fetchedTables);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load tables:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();

    // Real-time Firestore subscription to table documents
    const unsub = tableService.subscribeToTables(
      (liveTables) => {
        setTables(liveTables);
        setLoading(false);
      },
      selectedFloorId,
      businessId
    );

    return () => unsub();
  }, [businessId, selectedFloorId]);

  const handleCreateFloor = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newFloorName.trim()) {
      setFloorError('Floor name is required');
      return;
    }
    setIsCreatingFloor(true);
    setFloorError('');
    try {
      const nextLevel = floors.length + 1;
      await tableService.addFloor(newFloorName.trim(), nextLevel, businessId);
      setNewFloorName('');
      setIsFloorModalOpen(false);
      await loadData();
    } catch (err: any) {
      setFloorError(err?.message || 'Failed to create floor');
    } finally {
      setIsCreatingFloor(false);
    }
  };

  const handleSaveTable = async (data: Partial<Table>) => {
    if (editingTable) {
      await tableService.updateTable(editingTable.id, data, businessId);
    } else {
      await tableService.addTable(data, businessId);
    }
    await loadData();
  };

  const handleDeleteTable = async (id: string) => {
    if (window.confirm('Are you sure you want to delete this table?')) {
      await tableService.deleteTable(id, businessId);
      await loadData();
    }
  };

  const handleStatusChange = async (tableId: string, newStatus: TableStatus) => {
    // Optimistic update
    setTables((prev) =>
      prev.map((t) => (t.id === tableId ? { ...t, status: newStatus } : t))
    );
    await tableService.updateTableStatus(tableId, newStatus, businessId);
  };

  // Filter tables by floor and search query
  const filteredTables = tables.filter((t) => {
    const matchesFloor = selectedFloorId === 'all' || t.floor_id === selectedFloorId;
    const matchesSearch =
      !search.trim() ||
      t.table_number.toLowerCase().includes(search.toLowerCase()) ||
      (t.floor_name && t.floor_name.toLowerCase().includes(search.toLowerCase()));
    return matchesFloor && matchesSearch;
  });

  const availableCount = tables.filter((t) => t.status === 'Available').length;
  const occupiedCount = tables.filter((t) => t.status === 'Occupied').length;
  const reservedCount = tables.filter((t) => t.status === 'Reserved').length;

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Tables & QR Code Management</h1>
          <p className="admin-page-subtitle">
            Manage floor plans, seating capacities, and instant QR codes for contactless dining.
          </p>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
          <button
            onClick={() => {
              setNewFloorName('');
              setFloorError('');
              setIsFloorModalOpen(true);
            }}
            className="admin-btn admin-btn-secondary"
          >
            <Plus size={16} />
            <span>Add Floor</span>
          </button>

          <button
            onClick={() => {
              setEditingTable(null);
              setIsModalOpen(true);
            }}
            className="admin-btn admin-btn-primary"
          >
            <Plus size={16} />
            <span>Add Dining Table</span>
          </button>
        </div>
      </div>

      {/* Metrics Row */}
      <div className="admin-stat-row">
        <div className="admin-stat-card">
          <span className="admin-stat-label">Total Tables</span>
          <span className="admin-stat-value">{tables.length}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Available (Ready)</span>
          <span className="admin-stat-value" style={{ color: '#059669' }}>{availableCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Occupied (Dining)</span>
          <span className="admin-stat-value" style={{ color: '#d97706' }}>{occupiedCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Reserved</span>
          <span className="admin-stat-value" style={{ color: '#2563eb' }}>{reservedCount}</span>
        </div>
      </div>

      {/* Filter and Search Bar */}
      <div className="admin-card">
        <div className="admin-card-header">
          {/* Floor tabs */}
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
            <button
              onClick={() => setSelectedFloorId('all')}
              className={`admin-btn admin-btn-sm ${selectedFloorId === 'all' ? 'admin-btn-primary' : 'admin-btn-secondary'}`}
            >
              All Floors ({tables.length})
            </button>
            {floors.map((fl) => {
              const count = tables.filter((t) => t.floor_id === fl.id).length;
              return (
                <button
                  key={fl.id}
                  onClick={() => setSelectedFloorId(fl.id)}
                  className={`admin-btn admin-btn-sm ${selectedFloorId === fl.id ? 'admin-btn-primary' : 'admin-btn-secondary'}`}
                >
                  {fl.name} ({count})
                </button>
              );
            })}
          </div>

          <div style={{ position: 'relative', width: '240px' }}>
            <Search size={15} style={{ position: 'absolute', left: '10px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
            <input
              type="text"
              placeholder="Search table #…"
              className="admin-input"
              style={{ paddingLeft: '32px', fontSize: '12.5px' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
        </div>

        {/* Tables Grid */}
        <div style={{ padding: '24px' }}>
          {loading ? (
            <div style={{ textAlign: 'center', padding: '50px 0' }}>
              <div className="spinner-primary"></div>
              <p style={{ marginTop: '10px', color: 'var(--text-muted)', fontSize: '13.5px' }}>Loading dining tables…</p>
            </div>
          ) : filteredTables.length === 0 ? (
            <div style={{ textAlign: 'center', padding: '60px 20px', color: 'var(--text-muted)' }}>
              <AlertCircle size={36} style={{ margin: '0 auto 12px', opacity: 0.4 }} />
              <h3 style={{ fontSize: '16px', fontWeight: 700, color: 'var(--text-main)' }}>No dining tables found</h3>
              <p style={{ fontSize: '13px', marginTop: '4px' }}>Add a new table using the button above to begin generating QR codes.</p>
            </div>
          ) : (
            <div style={{
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fill, minmax(260px, 1fr))',
              gap: '18px',
            }}>
              {filteredTables.map((tbl) => {
                const isAvail = tbl.status === 'Available';
                const isOccupied = tbl.status === 'Occupied';
                const isReserved = tbl.status === 'Reserved';

                return (
                  <div
                    key={tbl.id}
                    style={{
                      background: '#ffffff',
                      border: '1px solid var(--border)',
                      borderRadius: 'var(--radius-lg)',
                      padding: '20px',
                      boxShadow: 'var(--shadow-xs)',
                      display: 'flex',
                      flexDirection: 'column',
                      justifyContent: 'space-between',
                      borderTop: `4px solid ${isAvail ? '#10b981' : isOccupied ? '#f59e0b' : '#3b82f6'}`,
                    }}
                  >
                    <div>
                      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '12px' }}>
                        <div>
                          <span style={{ fontSize: '11.5px', fontWeight: 700, color: 'var(--text-muted)', textTransform: 'uppercase' }}>
                            {tbl.floor_name || 'Main Hall'}
                          </span>
                          <h3 style={{ fontSize: '20px', fontWeight: 800, color: 'var(--text-main)', marginTop: '2px' }}>
                            Table {tbl.table_number}
                          </h3>
                        </div>

                        <select
                          value={tbl.status}
                          onChange={(e) => handleStatusChange(tbl.id, e.target.value as TableStatus)}
                          className={`badge-pill badge-${isAvail ? 'success' : isOccupied ? 'warning' : 'primary'}`}
                          style={{ border: 'none', cursor: 'pointer', outline: 'none' }}
                        >
                          <option value="Available">Available</option>
                          <option value="Occupied">Occupied</option>
                          <option value="Reserved">Reserved</option>
                        </select>
                      </div>

                      <div style={{ display: 'flex', alignItems: 'center', gap: '6px', fontSize: '13px', color: 'var(--text-body)', marginBottom: '18px' }}>
                        <Users size={15} style={{ color: 'var(--text-muted)' }} />
                        <span>Seats up to <strong>{tbl.seating_capacity} guests</strong></span>
                      </div>
                    </div>

                    <div style={{ display: 'flex', alignItems: 'center', gap: '8px', borderTop: '1px solid var(--border-subtle)', paddingTop: '14px' }}>
                      <button
                        onClick={() => setQrModalTable(tbl)}
                        className="admin-btn admin-btn-primary admin-btn-sm"
                        style={{ flex: 1 }}
                      >
                        <QrCode size={14} />
                        <span>QR Code</span>
                      </button>

                      <button
                        onClick={() => {
                          setEditingTable(tbl);
                          setIsModalOpen(true);
                        }}
                        className="admin-btn admin-btn-secondary admin-btn-sm"
                        title="Edit table"
                      >
                        <Edit2 size={13} />
                      </button>

                      <button
                        onClick={() => handleDeleteTable(tbl.id)}
                        className="admin-btn admin-btn-secondary admin-btn-sm"
                        style={{ color: '#ef4444' }}
                        title="Delete table"
                      >
                        <Trash2 size={13} />
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </div>

      {/* Add / Edit Table Modal */}
      <TableModal
        table={editingTable}
        floors={floors}
        isOpen={isModalOpen}
        onClose={() => setIsModalOpen(false)}
        onSave={handleSaveTable}
      />

      {/* QR Code Modal */}
      <QRCodeModal
        table={qrModalTable}
        businessId={businessId}
        onClose={() => setQrModalTable(null)}
      />

      {/* Add Floor Modal */}
      {isFloorModalOpen && (
        <div className="admin-modal-backdrop" onClick={() => setIsFloorModalOpen(false)}>
          <div className="admin-modal" style={{ maxWidth: '440px' }} onClick={(e) => e.stopPropagation()}>
            <div className="admin-modal-head">
              <h3 className="admin-modal-title">Add Dining Floor</h3>
              <button className="admin-modal-close" onClick={() => setIsFloorModalOpen(false)}>
                <X size={20} />
              </button>
            </div>
            <form onSubmit={handleCreateFloor}>
              <div className="admin-modal-body">
                {floorError && (
                  <div style={{ background: '#fef2f2', border: '1px solid #fecaca', color: '#b91c1c', padding: '10px 14px', borderRadius: '8px', fontSize: '13px' }}>
                    {floorError}
                  </div>
                )}
                <div className="admin-form-group">
                  <label className="admin-label">Floor Name *</label>
                  <input
                    type="text"
                    required
                    placeholder="e.g. Ground Floor, 1st Floor, Terrace"
                    className="admin-input"
                    value={newFloorName}
                    onChange={(e) => setNewFloorName(e.target.value)}
                    autoFocus
                  />
                </div>
              </div>
              <div className="admin-modal-foot">
                <button
                  type="button"
                  onClick={() => setIsFloorModalOpen(false)}
                  className="admin-btn admin-btn-secondary"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={isCreatingFloor}
                  className="admin-btn admin-btn-primary"
                >
                  {isCreatingFloor ? 'Creating…' : 'Create Floor'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
};

export default TablesManagement;
