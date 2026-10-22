import React, { useState } from 'react';
import { X, Plus, Trash2, CheckCircle2 } from 'lucide-react';
import { Category, BulkProductRow, ProductType } from '@/types';
import { productService } from '@/services/productService';

interface BulkAddModalProps {
  categories: Category[];
  businessId: string;
  isOpen: boolean;
  onClose: () => void;
  onSuccess: () => void;
}

export const BulkAddModal: React.FC<BulkAddModalProps> = ({
  categories,
  businessId,
  isOpen,
  onClose,
  onSuccess,
}) => {
  const [rows, setRows] = useState<BulkProductRow[]>([
    { key: '1', name: '', category_id: categories[0]?.id || '', price: '', cost_price: '', barcode: '', sku: '', product_type: 'Normal', is_in_stock: true },
    { key: '2', name: '', category_id: categories[0]?.id || '', price: '', cost_price: '', barcode: '', sku: '', product_type: 'Normal', is_in_stock: true },
    { key: '3', name: '', category_id: categories[0]?.id || '', price: '', cost_price: '', barcode: '', sku: '', product_type: 'Normal', is_in_stock: true },
  ]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  if (!isOpen) return null;

  const handleAddRow = () => {
    setRows([
      ...rows,
      {
        key: Date.now().toString(),
        name: '',
        category_id: categories[0]?.id || '',
        price: '',
        cost_price: '',
        barcode: '',
        sku: '',
        product_type: 'Normal',
        is_in_stock: true,
      },
    ]);
  };

  const handleRemoveRow = (idx: number) => {
    if (rows.length <= 1) return;
    setRows(rows.filter((_, i) => i !== idx));
  };

  const handleChange = (idx: number, field: keyof BulkProductRow, val: any) => {
    const updated = [...rows];
    updated[idx] = { ...updated[idx], [field]: val };
    setRows(updated);
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    const validRows = rows.filter((r) => r.name.trim() && Number(r.price) >= 0);
    if (validRows.length === 0) {
      setError('Please provide at least one valid product with name and price.');
      return;
    }

    setLoading(true);
    setError('');

    try {
      await productService.bulkAddProducts(validRows, businessId);
      onSuccess();
      onClose();
    } catch (err: any) {
      setError(err.message || 'Failed to bulk insert products.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div className="admin-modal modal-xl" onClick={(e) => e.stopPropagation()}>
        <div className="admin-modal-head">
          <h3 className="admin-modal-title">Bulk Add Products</h3>
          <button className="admin-modal-close" onClick={onClose}>
            <X size={20} />
          </button>
        </div>

        <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div className="admin-modal-body" style={{ maxHeight: '70vh' }}>
            {error && (
              <div style={{ background: '#fef2f2', border: '1px solid #fecaca', color: '#b91c1c', padding: '10px 14px', borderRadius: '8px', fontSize: '13px' }}>
                {error}
              </div>
            )}

            <div className="admin-table-responsive">
              <table className="admin-table" style={{ fontSize: '12.5px' }}>
                <thead>
                  <tr>
                    <th style={{ minWidth: '180px' }}>Product Name *</th>
                    <th style={{ minWidth: '140px' }}>Category</th>
                    <th style={{ minWidth: '90px' }}>Price (₹) *</th>
                    <th style={{ minWidth: '90px' }}>Cost (₹)</th>
                    <th style={{ minWidth: '110px' }}>Type</th>
                    <th style={{ minWidth: '110px' }}>Barcode</th>
                    <th style={{ width: '40px' }}></th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((row, idx) => (
                    <tr key={row.key}>
                      <td>
                        <input
                          type="text"
                          required
                          placeholder="Dish or Drink name"
                          className="admin-input"
                          style={{ padding: '6px 8px', fontSize: '12px' }}
                          value={row.name}
                          onChange={(e) => handleChange(idx, 'name', e.target.value)}
                        />
                      </td>
                      <td>
                        <select
                          className="admin-select"
                          style={{ padding: '6px 8px', fontSize: '12px' }}
                          value={row.category_id}
                          onChange={(e) => handleChange(idx, 'category_id', e.target.value)}
                        >
                          {categories.map((c) => (
                            <option key={c.id} value={c.id}>
                              {c.name}
                            </option>
                          ))}
                        </select>
                      </td>
                      <td>
                        <input
                          type="number"
                          step="0.01"
                          required
                          placeholder="0.00"
                          className="admin-input"
                          style={{ padding: '6px 8px', fontSize: '12px' }}
                          value={row.price}
                          onChange={(e) => handleChange(idx, 'price', e.target.value)}
                        />
                      </td>
                      <td>
                        <input
                          type="number"
                          step="0.01"
                          placeholder="0.00"
                          className="admin-input"
                          style={{ padding: '6px 8px', fontSize: '12px' }}
                          value={row.cost_price}
                          onChange={(e) => handleChange(idx, 'cost_price', e.target.value)}
                        />
                      </td>
                      <td>
                        <select
                          className="admin-select"
                          style={{ padding: '6px 8px', fontSize: '12px' }}
                          value={row.product_type}
                          onChange={(e) => handleChange(idx, 'product_type', e.target.value as ProductType)}
                        >
                          <option value="Normal">Normal</option>
                          <option value="Combo">Combo</option>
                          <option value="Modifier">Modifier</option>
                        </select>
                      </td>
                      <td>
                        <input
                          type="text"
                          placeholder="Barcode"
                          className="admin-input"
                          style={{ padding: '6px 8px', fontSize: '12px' }}
                          value={row.barcode}
                          onChange={(e) => handleChange(idx, 'barcode', e.target.value)}
                        />
                      </td>
                      <td>
                        <button
                          type="button"
                          onClick={() => handleRemoveRow(idx)}
                          style={{ background: 'none', border: 'none', color: '#ef4444', cursor: 'pointer' }}
                        >
                          <Trash2 size={15} />
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <button
              type="button"
              onClick={handleAddRow}
              className="admin-btn admin-btn-secondary admin-btn-sm"
              style={{ alignSelf: 'flex-start', marginTop: '10px' }}
            >
              <Plus size={14} />
              <span>Add Another Row</span>
            </button>
          </div>

          <div className="admin-modal-foot">
            <button type="button" onClick={onClose} className="admin-btn admin-btn-secondary">
              Cancel
            </button>
            <button type="submit" disabled={loading} className="admin-btn admin-btn-primary">
              {loading ? 'Inserting…' : 'Save All Products'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default BulkAddModal;
