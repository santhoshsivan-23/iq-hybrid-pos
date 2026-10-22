import React, { useState, useEffect } from 'react';
import {
  Plus,
  Package,
  Layers,
  Search,
  Edit2,
  Trash2,
  Image as ImageIcon,
  CheckCircle,
  XCircle,
  Printer,
} from 'lucide-react';
import { useAdminAuth } from '@/admin/context/AdminAuthContext';
import { useBusiness } from '@/shared/context/BusinessContext';
import { productService } from '@/services/productService';
import { categoryService } from '@/services/categoryService';
import { pdfService } from '@/services/pdfService';
import { EmailReportModal } from '@/admin/components/EmailReportModal';
import { Product, Category } from '@/types';
import { formatCurrency } from '@/shared/utils/formatters';
import ProductModal from './ProductModal';
import BulkAddModal from './BulkAddModal';

export const ProductInventory: React.FC = () => {
  const { user } = useAdminAuth();
  const { businessId: contextBusinessId } = useBusiness();
  const businessId = user?.business_id || contextBusinessId;

  const [products, setProducts] = useState<Product[]>([]);
  const [categories, setCategories] = useState<Category[]>([]);
  const [selectedCategory, setSelectedCategory] = useState<string>('all');
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);

  // Pagination
  const [page, setPage] = useState(1);
  const limit = 20;

  // Modals
  const [editingProduct, setEditingProduct] = useState<Product | null>(null);
  const [isSingleModalOpen, setIsSingleModalOpen] = useState(false);
  const [isBulkModalOpen, setIsBulkModalOpen] = useState(false);
  const [isBarcodeModalOpen, setIsBarcodeModalOpen] = useState(false);

  const loadData = async () => {
    try {
      const [catList, prodRes] = await Promise.all([
        categoryService.getCategories(undefined, businessId).catch(() => []),
        productService.getProducts({
          businessId,
          categoryId: selectedCategory,
          search,
          limit: 100, // Load current set for client-side display
        }).catch(() => ({ products: [], total: 0, hasMore: false })),
      ]);

      setCategories(catList);
      setProducts(prodRes.products);
      setLoading(false);
    } catch (err) {
      console.error('Failed to load products:', err);
      setLoading(false);
    }
  };

  useEffect(() => {
    loadData();
  }, [businessId, selectedCategory]);

  const handleToggleStock = async (product: Product) => {
    const nextState = !product.is_in_stock;
    // Optimistic UI update
    setProducts((prev) =>
      prev.map((p) => (p.id === product.id ? { ...p, is_in_stock: nextState } : p))
    );
    await productService.toggleStockStatus(product.id, nextState, businessId);
  };

  const handleDelete = async (id: string) => {
    if (window.confirm('Are you sure you want to delete this product?')) {
      await productService.deleteProduct(id, businessId);
      await loadData();
    }
  };

  const handleSaveProduct = async (data: Partial<Product>) => {
    if (editingProduct) {
      await productService.updateProduct(editingProduct.id, data, businessId);
    } else {
      await productService.addProduct(data as any, businessId);
    }
    await loadData();
  };

  // Filtered list
  const filtered = products.filter((p) => {
    if (!search.trim()) return true;
    const s = search.toLowerCase();
    return (
      p.name.toLowerCase().includes(s) ||
      (p.barcode && p.barcode.toLowerCase().includes(s)) ||
      (p.sku && p.sku.toLowerCase().includes(s))
    );
  });

  const totalCount = products.length;
  const normalCount = products.filter((p) => p.product_type === 'Normal').length;
  const comboCount = products.filter((p) => p.product_type === 'Combo').length;
  const modifierCount = products.filter((p) => p.product_type === 'Modifier').length;

  return (
    <div className="admin-page-container">
      <div className="admin-page-head">
        <div>
          <h1 className="admin-page-title">Product Inventory</h1>
          <p className="admin-page-subtitle">
            Normal, combo and modifier products. Everything added here is available on the live menu immediately.
          </p>
        </div>

        <div style={{ display: 'flex', gap: '10px' }}>
          <button
            onClick={() => setIsBarcodeModalOpen(true)}
            className="admin-btn admin-btn-secondary"
            title="Generate and print barcode sticker sheet"
          >
            <Printer size={16} />
            <span>Barcode Stickers</span>
          </button>

          <button
            onClick={() => setIsBulkModalOpen(true)}
            className="admin-btn admin-btn-secondary"
          >
            <Layers size={16} />
            <span>Bulk Add</span>
          </button>

          <button
            onClick={() => {
              setEditingProduct(null);
              setIsSingleModalOpen(true);
            }}
            className="admin-btn admin-btn-primary"
          >
            <Plus size={16} />
            <span>Add Product</span>
          </button>
        </div>
      </div>

      {/* Stats Row */}
      <div className="admin-stat-row">
        <div className="admin-stat-card">
          <span className="admin-stat-label">Total Products</span>
          <span className="admin-stat-value">{totalCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Normal Dishes</span>
          <span className="admin-stat-value">{normalCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Combo Meals</span>
          <span className="admin-stat-value">{comboCount}</span>
        </div>
        <div className="admin-stat-card">
          <span className="admin-stat-label">Modifiers / Addons</span>
          <span className="admin-stat-value">{modifierCount}</span>
        </div>
      </div>

      {/* Filter and Table Card */}
      <div className="admin-card">
        <div className="admin-card-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
            <h2 className="admin-card-title">Catalogue Items</h2>
            <span className="badge-pill badge-primary">{filtered.length} visible</span>
          </div>

          <div style={{ display: 'flex', alignItems: 'center', gap: '10px', flexWrap: 'wrap' }}>
            <select
              className="admin-select"
              style={{ width: 'auto', padding: '7px 12px', fontSize: '13px' }}
              value={selectedCategory}
              onChange={(e) => setSelectedCategory(e.target.value)}
            >
              <option value="all">All Categories</option>
              {categories.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>

            <div style={{ position: 'relative', width: '220px' }}>
              <Search size={15} style={{ position: 'absolute', left: '10px', top: '50%', transform: 'translateY(-50%)', color: '#94a3b8' }} />
              <input
                type="text"
                placeholder="Search name, SKU…"
                className="admin-input"
                style={{ paddingLeft: '32px', fontSize: '12.5px' }}
                value={search}
                onChange={(e) => setSearch(e.target.value)}
              />
            </div>
          </div>
        </div>

        <div className="admin-table-responsive">
          <table className="admin-table">
            <thead>
              <tr>
                <th style={{ width: '60px' }}>Image</th>
                <th>Product Details</th>
                <th>Category</th>
                <th>Selling Price</th>
                <th>Type</th>
                <th>Stock Status</th>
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
                    No products found matching the criteria.
                  </td>
                </tr>
              ) : (
                filtered.map((prod) => (
                  <tr key={prod.id}>
                    <td>
                      {prod.image_url ? (
                        <img
                          src={prod.image_url}
                          alt={prod.name}
                          style={{ width: '42px', height: '42px', borderRadius: '8px', objectFit: 'cover', border: '1px solid var(--border)' }}
                        />
                      ) : (
                        <div style={{ width: '42px', height: '42px', borderRadius: '8px', background: '#f1f5f9', display: 'flex', alignItems: 'center', justifyContent: 'center', color: '#94a3b8' }}>
                          <ImageIcon size={18} />
                        </div>
                      )}
                    </td>
                    <td>
                      <div style={{ fontWeight: 700, color: 'var(--text-main)', fontSize: '14px' }}>{prod.name}</div>
                      <div style={{ display: 'flex', gap: '8px', marginTop: '2px' }}>
                        {prod.sku && <span className="code-chip">SKU: {prod.sku}</span>}
                        {prod.barcode && <span className="code-chip">{prod.barcode}</span>}
                      </div>
                    </td>
                    <td>
                      <span className="badge-pill badge-neutral">
                        {prod.category_name || categories.find((c) => c.id === prod.category_id)?.name || 'General'}
                      </span>
                    </td>
                    <td>
                      <span style={{ fontWeight: 800, color: 'var(--text-main)' }}>
                        {formatCurrency(prod.price)}
                      </span>
                      {prod.cost_price ? (
                        <div style={{ fontSize: '11px', color: 'var(--text-muted)' }}>
                          Cost: {formatCurrency(prod.cost_price)}
                        </div>
                      ) : null}
                    </td>
                    <td>
                      <span className={`badge-pill badge-${prod.product_type === 'Combo' ? 'warning' : prod.product_type === 'Modifier' ? 'primary' : 'neutral'}`}>
                        {prod.product_type}
                      </span>
                    </td>
                    <td>
                      <button
                        onClick={() => handleToggleStock(prod)}
                        className={`admin-btn admin-btn-sm ${prod.is_in_stock ? 'admin-btn-secondary' : 'admin-btn-danger'}`}
                        style={{ fontSize: '12px', gap: '4px' }}
                      >
                        {prod.is_in_stock ? (
                          <>
                            <CheckCircle size={13} style={{ color: '#10b981' }} />
                            <span>In Stock</span>
                          </>
                        ) : (
                          <>
                            <XCircle size={13} />
                            <span>Out of Stock</span>
                          </>
                        )}
                      </button>
                    </td>
                    <td style={{ textAlign: 'right' }}>
                      <div style={{ display: 'inline-flex', gap: '6px' }}>
                        <button
                          onClick={() => {
                            setEditingProduct(prod);
                            setIsSingleModalOpen(true);
                          }}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          title="Edit product"
                        >
                          <Edit2 size={13} />
                        </button>
                        <button
                          onClick={() => handleDelete(prod.id)}
                          className="admin-btn admin-btn-secondary admin-btn-sm"
                          style={{ color: '#ef4444' }}
                          title="Delete product"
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

      {/* Modals */}
      <ProductModal
        product={editingProduct}
        categories={categories}
        businessId={businessId}
        isOpen={isSingleModalOpen}
        onClose={() => setIsSingleModalOpen(false)}
        onSave={handleSaveProduct}
      />

      <BulkAddModal
        categories={categories}
        businessId={businessId}
        isOpen={isBulkModalOpen}
        onClose={() => setIsBulkModalOpen(false)}
        onSuccess={loadData}
      />

      {/* Barcode Stickers Print & Email Modal */}
      {isBarcodeModalOpen && (
        <EmailReportModal
          isOpen={isBarcodeModalOpen}
          onClose={() => setIsBarcodeModalOpen(false)}
          title="Print Product Barcode Sheet"
          defaultFilename={`Product_Barcodes_${new Date().toISOString().slice(0, 10)}.pdf`}
          defaultSubject={`IQ Restaurant POS — Product Barcode Sheet (${filtered.length} Items)`}
          getPdfDoc={() => pdfService.generateBarcodeSheetPdf(filtered, 'IQ Restaurant')}
          businessId={businessId}
          defaultRecipientEmail={user?.email || 'owner@restaurant.com'}
        />
      )}
    </div>
  );
};

export default ProductInventory;
