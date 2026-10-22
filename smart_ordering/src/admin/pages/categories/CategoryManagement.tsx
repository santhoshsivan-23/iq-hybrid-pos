import React, { useState, useEffect } from 'react';
import { Plus, Tags, Edit2, Trash2, Image as ImageIcon } from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { categoryService } from '@/services/categoryService';
import { Category } from '@/types';
import CategoryModal from './CategoryModal';

import { useBusiness } from '@/shared/context/BusinessContext';

export const CategoryManagement: React.FC = () => {
  const { user } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const businessId = user?.business_id || contextBusinessId;

  const [categories, setCategories] = useState<Category[]>([]);
  const [loading, setLoading] = useState(true);
  const [editingCategory, setEditingCategory] = useState<Category | null>(null);
  const [isModalOpen, setIsModalOpen] = useState(false);

  const loadData = async () => {
    try {
      const list = await categoryService.getCategories(undefined, businessId);
      setCategories(list);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load categories:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, [businessId]);

  const handleSave = async (data: Partial<Category>) => {
    if (editingCategory) {
      await categoryService.updateCategory(editingCategory.id, data, businessId);
    } else {
      await categoryService.addCategory(data, businessId);
    }
    await loadData();
  };

  const handleDelete = async (id: string) => {
    if (window.confirm('Are you sure you want to delete this category?')) {
      await categoryService.deleteCategory(id, businessId);
      await loadData();
    }
  };

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Category Management</h1>
          <p className="admin-page-subtitle">
            Organize dishes and beverages into menu sections. Categories control menu navigation on customer phones and POS.
          </p>
        </div>

        <button
          onClick={() => {
            setEditingCategory(null);
            setIsModalOpen(true);
          }}
          className="admin-btn admin-btn-primary"
        >
          <Plus size={16} />
          <span>Add Category</span>
        </button>
      </div>

      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Tags size={18} style={{ color: 'var(--primary)' }} />
            <h2 className="admin-card-title">All Categories ({categories.length})</h2>
          </div>
        </div>

        <div className="admin-table-responsive">
          <table className="admin-table">
            <thead>
              <tr>
                <th style={{ width: '60px' }}>Icon</th>
                <th>Category Name</th>
                <th>Description</th>
                <th>Sort Order</th>
                <th>Status</th>
                <th style={{ textAlign: 'right' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {loading ? (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '40px' }}>
                    <div className="spinner-primary"></div>
                  </td>
                </tr>
              ) : categories.length === 0 ? (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '40px', color: 'var(--text-muted)' }}>
                    No categories created yet. Click 'Add Category' above to create one.
                  </td>
                </tr>
              ) : (
                categories.map((cat) => (
                  <tr key={cat.id}>
                    <td>
                      {cat.image_url ? (
                        <img
                          src={cat.image_url}
                          alt={cat.name}
                          style={{ width: '38px', height: '38px', borderRadius: '8px', objectFit: 'cover', border: '1px solid var(--border)' }}
                        />
                      ) : (
                        <div style={{ width: '38px', height: '38px', borderRadius: '8px', background: '#f1f5f9', display: 'flex', alignItems: 'center', justifyContent: 'center', color: '#94a3b8' }}>
                          <ImageIcon size={16} />
                        </div>
                      )}
                    </td>
                    <td>
                      <span style={{ fontWeight: 700, color: 'var(--text-main)', fontSize: '14px' }}>
                        {cat.name}
                      </span>
                    </td>
                    <td>
                      <span style={{ color: 'var(--text-muted)', fontSize: '13px' }}>
                        {cat.description || '—'}
                      </span>
                    </td>
                    <td>
                      <span className="code-chip">#{cat.sort_order}</span>
                    </td>
                    <td>
                      <span className={`badge-pill badge-${cat.status === 'Active' ? 'success' : 'neutral'}`}>
                        {cat.status}
                      </span>
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <div style={{ display: 'inline-flex', gap: '6px' }}>
                        <button
                          onClick={() => {
                            setEditingCategory(cat);
                            setIsModalOpen(true);
                          }}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          title="Edit category"
                        >
                          <Edit2 size={13} />
                        </button>
                        <button
                          onClick={() => handleDelete(cat.id)}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          style={{ color: '#ef4444' }}
                          title="Delete category"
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

      <CategoryModal
        category={editingCategory}
        businessId={businessId}
        isOpen={isModalOpen}
        onClose={() => setIsModalOpen(false)}
        onSave={handleSave}
      />
    </div>
  );
};

export default CategoryManagement;
