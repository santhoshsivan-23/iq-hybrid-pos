import React, { useState, useEffect } from 'react';
import { X, Upload, Plus, Trash2, Image as ImageIcon } from 'lucide-react';
import { Product, Category, ProductType, ComboItem, ModifierGroup } from '@/types';
import { storageService } from '@/services/storageService';

interface ProductModalProps {
  product: Product | null;
  categories: Category[];
  businessId: string;
  isOpen: boolean;
  onClose: () => void;
  onSave: (data: Partial<Product>) => Promise<void>;
}

export const ProductModal: React.FC<ProductModalProps> = ({
  product,
  categories,
  businessId,
  isOpen,
  onClose,
  onSave,
}) => {
  const [name, setName] = useState('');
  const [description, setDescription] = useState('');
  const [price, setPrice] = useState('');
  const [costPrice, setCostPrice] = useState('');
  const [categoryId, setCategoryId] = useState('');
  const [barcode, setBarcode] = useState('');
  const [sku, setSku] = useState('');
  const [productType, setProductType] = useState<ProductType>('Normal');
  const [isInStock, setIsInStock] = useState(true);
  const [imageUrl, setImageUrl] = useState('');
  
  // Combos & Modifiers extras
  const [comboItems, setComboItems] = useState<ComboItem[]>([]);
  const [modifierGroups, setModifierGroups] = useState<ModifierGroup[]>([]);

  // State
  const [uploadingImage, setUploadingImage] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    if (product) {
      setName(product.name || '');
      setDescription(product.description || '');
      setPrice(String(product.price || ''));
      setCostPrice(String(product.cost_price || ''));
      setCategoryId(product.category_id || (categories[0]?.id || ''));
      setBarcode(product.barcode || '');
      setSku(product.sku || '');
      setProductType(product.product_type || 'Normal');
      setIsInStock(product.is_in_stock ?? true);
      setImageUrl(product.image_url || '');
      setComboItems(product.combo_items || []);
      setModifierGroups(product.modifier_groups || []);
    } else {
      setName('');
      setDescription('');
      setPrice('');
      setCostPrice('');
      setCategoryId(categories[0]?.id || '');
      setBarcode('');
      setSku('');
      setProductType('Normal');
      setIsInStock(true);
      setImageUrl('');
      setComboItems([]);
      setModifierGroups([]);
    }
    setError('');
  }, [product, categories, isOpen]);

  if (!isOpen) return null;

  const handleImageFileChange = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;

    setUploadingImage(true);
    setError('');

    try {
      const url = await storageService.uploadImage(file, 'products', businessId);
      setImageUrl(url);
    } catch (err: any) {
      setError(err.message || 'Failed to upload image.');
    } finally {
      setUploadingImage(false);
    }
  };

  const handleAddComboItem = () => {
    setComboItems([...comboItems, { product_id: '', product_name: '', quantity: 1 }]);
  };

  const handleRemoveComboItem = (index: number) => {
    setComboItems(comboItems.filter((_, i) => i !== index));
  };

  const handleAddModifierGroup = () => {
    setModifierGroups([
      ...modifierGroups,
      {
        id: Date.now().toString(),
        group_name: 'Choice Options',
        min_selection: 0,
        max_selection: 1,
        options: [{ id: '1', name: 'Standard', price: 0 }],
      },
    ]);
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim()) {
      setError('Product name is required.');
      return;
    }
    if (price === '' || isNaN(Number(price))) {
      setError('A valid selling price is required.');
      return;
    }

    setLoading(true);
    setError('');

    const selectedCategory = categories.find((c) => c.id === categoryId);

    try {
      await onSave({
        name: name.trim(),
        description: description.trim(),
        price: Number(price),
        cost_price: costPrice ? Number(costPrice) : 0,
        category_id: categoryId,
        category_name: selectedCategory?.name || 'Uncategorized',
        barcode: barcode.trim(),
        sku: sku.trim(),
        product_type: productType,
        is_in_stock: isInStock,
        image_url: imageUrl,
        combo_items: productType === 'Combo' ? comboItems : [],
        modifier_groups: productType === 'Modifier' ? modifierGroups : [],
      });
      onClose();
    } catch (err: any) {
      setError(err.message || 'Failed to save product.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div className="admin-modal modal-wide" onClick={(e) => e.stopPropagation()}>
        <div className="admin-modal-head">
          <h3 className="admin-modal-title">
            {product ? `Edit Product · ${product.name}` : 'Add New Product'}
          </h3>
          <button className="admin-modal-close" onClick={onClose}>
            <X size={20} />
          </button>
        </div>

        <form onSubmit={handleSubmit} style={{ overflowY: 'auto' }}>
          <div className="admin-modal-body">
            {error && (
              <div style={{ background: '#fef2f2', border: '1px solid #fecaca', color: '#b91c1c', padding: '10px 14px', borderRadius: '8px', fontSize: '13px' }}>
                {error}
              </div>
            )}

            {/* Product Type Selector */}
            <div className="admin-form-group">
              <label className="admin-label">Product Type</label>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: '10px' }}>
                {(['Normal', 'Combo', 'Modifier'] as ProductType[]).map((t) => (
                  <button
                    key={t}
                    type="button"
                    onClick={() => setProductType(t)}
                    style={{
                      padding: '10px',
                      borderRadius: '8px',
                      border: `1.5px solid ${productType === t ? 'var(--primary)' : 'var(--border)'}`,
                      background: productType === t ? 'var(--primary-light)' : '#ffffff',
                      color: productType === t ? 'var(--primary-dark)' : 'var(--text-body)',
                      fontWeight: 700,
                      fontSize: '13px',
                      cursor: 'pointer',
                    }}
                  >
                    {t} Product
                  </button>
                ))}
              </div>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '2fr 1fr', gap: '16px' }}>
              <div className="admin-form-group">
                <label className="admin-label">Product Name *</label>
                <input
                  type="text"
                  required
                  placeholder="e.g. Classic Cheese Burger"
                  className="admin-input"
                  value={name}
                  onChange={(e) => setName(e.target.value)}
                />
              </div>

              <div className="admin-form-group">
                <label className="admin-label">Category</label>
                <select
                  className="admin-select"
                  value={categoryId}
                  onChange={(e) => setCategoryId(e.target.value)}
                >
                  {categories.map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
                </select>
              </div>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '16px' }}>
              <div className="admin-form-group">
                <label className="admin-label">Selling Price (₹) *</label>
                <input
                  type="number"
                  step="0.01"
                  required
                  placeholder="249.00"
                  className="admin-input"
                  value={price}
                  onChange={(e) => setPrice(e.target.value)}
                />
              </div>

              <div className="admin-form-group">
                <label className="admin-label">Cost Price (₹)</label>
                <input
                  type="number"
                  step="0.01"
                  placeholder="120.00"
                  className="admin-input"
                  value={costPrice}
                  onChange={(e) => setCostPrice(e.target.value)}
                />
              </div>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '16px' }}>
              <div className="admin-form-group">
                <label className="admin-label">SKU</label>
                <input
                  type="text"
                  placeholder="e.g. BUR-01"
                  className="admin-input"
                  value={sku}
                  onChange={(e) => setSku(e.target.value)}
                />
              </div>

              <div className="admin-form-group">
                <label className="admin-label">Barcode</label>
                <input
                  type="text"
                  placeholder="e.g. 890123456789"
                  className="admin-input"
                  value={barcode}
                  onChange={(e) => setBarcode(e.target.value)}
                />
              </div>
            </div>

            {/* Image Upload */}
            <div className="admin-form-group">
              <label className="admin-label">Product Image</label>
              <div style={{ display: 'flex', alignItems: 'center', gap: '14px' }}>
                {imageUrl ? (
                  <img
                    src={imageUrl}
                    alt="Preview"
                    style={{ width: '56px', height: '56px', borderRadius: '10px', objectFit: 'cover', border: '1px solid var(--border)' }}
                  />
                ) : (
                  <div style={{ width: '56px', height: '56px', borderRadius: '10px', background: '#f1f5f9', display: 'flex', alignItems: 'center', justifyContent: 'center', color: '#94a3b8' }}>
                    <ImageIcon size={22} />
                  </div>
                )}
                
                <div>
                  <label
                    className="admin-btn admin-btn-secondary admin-btn-sm"
                    style={{ cursor: 'pointer', display: 'inline-flex' }}
                  >
                    <Upload size={13} />
                    <span>{uploadingImage ? 'Uploading…' : 'Upload Image'}</span>
                    <input
                      type="file"
                      accept="image/jpeg,image/png,image/webp"
                      onChange={handleImageFileChange}
                      style={{ display: 'none' }}
                      disabled={uploadingImage}
                    />
                  </label>
                  <p style={{ fontSize: '11px', color: 'var(--text-muted)', marginTop: '4px' }}>
                    Max 5MB (JPG, PNG, WEBP)
                  </p>
                </div>
              </div>
            </div>

            {/* Extras for Combos */}
            {productType === 'Combo' && (
              <div style={{ background: '#f8fafc', padding: '16px', borderRadius: '12px', border: '1px solid var(--border)' }}>
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '10px' }}>
                  <label className="admin-label" style={{ margin: 0 }}>Combo Bundled Items</label>
                  <button type="button" onClick={handleAddComboItem} className="admin-btn admin-btn-secondary admin-btn-sm">
                    <Plus size={13} />
                    <span>Add Item</span>
                  </button>
                </div>

                {comboItems.length === 0 ? (
                  <p style={{ fontSize: '12px', color: 'var(--text-muted)' }}>No items bundled yet. Click 'Add Item' above.</p>
                ) : (
                  comboItems.map((item, i) => (
                    <div key={i} style={{ display: 'flex', gap: '8px', marginBottom: '8px', alignItems: 'center' }}>
                      <input
                        type="text"
                        placeholder="Item name (e.g. French Fries)"
                        className="admin-input"
                        style={{ flex: 1, padding: '6px 10px', fontSize: '12.5px' }}
                        value={item.product_name}
                        onChange={(e) => {
                          const updated = [...comboItems];
                          updated[i].product_name = e.target.value;
                          setComboItems(updated);
                        }}
                      />
                      <input
                        type="number"
                        min="1"
                        placeholder="Qty"
                        className="admin-input"
                        style={{ width: '70px', padding: '6px 10px', fontSize: '12.5px' }}
                        value={item.quantity}
                        onChange={(e) => {
                          const updated = [...comboItems];
                          updated[i].quantity = Number(e.target.value) || 1;
                          setComboItems(updated);
                        }}
                      />
                      <button type="button" onClick={() => handleRemoveComboItem(i)} style={{ background: 'none', border: 'none', color: '#ef4444', cursor: 'pointer' }}>
                        <Trash2 size={16} />
                      </button>
                    </div>
                  ))
                )}
              </div>
            )}

            {/* Availability */}
            <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
              <input
                type="checkbox"
                id="stock-toggle"
                checked={isInStock}
                onChange={(e) => setIsInStock(e.target.checked)}
                style={{ width: '18px', height: '18px', accentColor: 'var(--primary)', cursor: 'pointer' }}
              />
              <label htmlFor="stock-toggle" style={{ fontSize: '13.5px', fontWeight: 600, color: 'var(--text-main)', cursor: 'pointer' }}>
                Item is available immediately in inventory
              </label>
            </div>
          </div>

          <div className="admin-modal-foot">
            <button type="button" onClick={onClose} className="admin-btn admin-btn-secondary">
              Cancel
            </button>
            <button type="submit" disabled={loading} className="admin-btn admin-btn-primary">
              {loading ? 'Saving…' : 'Save Product'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default ProductModal;
