import React, { useState, useEffect } from 'react';
import { resetPageScroll } from '../utils/scroll';
import {
  HiUser,
  HiOutlineUserCircle,
  HiOutlinePhone,
  HiOutlineArrowLeft,
  HiCheckBadge,
  HiPencilSquare,
  HiCheck,
  HiXMark,
  HiArrowRightOnRectangle,
  HiOutlineSparkles,
  HiOutlineBuildingStorefront,
  HiExclamationTriangle,
  HiCheckCircle,
} from 'react-icons/hi2';
import { updateCustomerProfile } from '../api/api';

export default function AccountView({
  customer,
  token = '',
  tableNameDisplay = '',
  tableId = null,
  businessId = null,
  isTakeaway = false,
  onLogout,
  onUpdateCustomer,
  onBackToMenu,
}) {
  const [isEditing, setIsEditing] = useState(false);
  const [editName, setEditName] = useState(customer?.name || '');

  // Enforce independent page navigation: start from the top
  useEffect(() => {
    resetPageScroll();
  }, []);
  const [editPhone, setEditPhone] = useState(customer?.phone || '');
  const [isSaving, setIsSaving] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [successMessage, setSuccessMessage] = useState('');

  if (!customer) {
    return (
      <div className="table-status-hero-card animate-fade-in">
        <div
          className="table-status-icon-lg occupied"
          style={{ display: 'flex', alignItems: 'center', justifyContent: 'center' }}
        >
          <HiOutlineUserCircle size={44} color="#dc2626" />
        </div>
        <h2 className="table-status-title-lg">Not Signed In</h2>
        <p className="table-status-desc-lg">
          Please sign in to view your profile and active table orders.
        </p>
        <button
          className="account-btn"
          style={{
            maxWidth: '240px',
            margin: '0 auto',
            minHeight: '48px',
            padding: '12px 24px',
            borderRadius: '14px',
            background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
            color: '#ffffff',
            border: 'none',
            fontWeight: 700,
            fontSize: '15px',
            cursor: 'pointer',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: '8px',
          }}
          onClick={onBackToMenu}
        >
          <HiOutlineSparkles size={18} />
          <span>Go to Menu</span>
        </button>
      </div>
    );
  }

  const handleStartEdit = () => {
    setEditName(customer.name || '');
    setEditPhone(customer.phone || '');
    setErrorMessage('');
    setSuccessMessage('');
    setIsEditing(true);
  };

  const handleCancelEdit = () => {
    setEditName(customer.name || '');
    setEditPhone(customer.phone || '');
    setErrorMessage('');
    setIsEditing(false);
  };

  const handleSaveProfile = async (e) => {
    e.preventDefault();
    setErrorMessage('');
    setSuccessMessage('');

    if (!editName.trim()) {
      setErrorMessage('Please enter your full name.');
      return;
    }

    if (!editPhone.trim()) {
      setErrorMessage('Please enter your phone number.');
      return;
    }

    setIsSaving(true);

    try {
      const storedBiz = businessId
        || (typeof sessionStorage !== 'undefined' ? sessionStorage.getItem('smart_ordering_business_id') : null)
        || (typeof localStorage !== 'undefined' ? localStorage.getItem('smart_ordering_business_id') : null);

      const payload = {
        customer_id: customer.id,
        name: editName.trim(),
        phone: editPhone.trim(),
        ...(storedBiz ? { business_id: storedBiz } : {}),
      };

      const res = await updateCustomerProfile(payload, token);

      if (res && res.success && res.customer) {
        setSuccessMessage('Profile updated successfully!');
        if (onUpdateCustomer) {
          onUpdateCustomer(res.customer);
        }
        setIsEditing(false);
      } else {
        setErrorMessage(res?.message || 'Failed to update profile. Please try again.');
      }
    } catch (err) {
      console.error('Update profile error:', err);
      setErrorMessage('Network error while updating profile. Please try again.');
    } finally {
      setIsSaving(false);
    }
  };

  return (
    <div className="animate-fade-in" style={{ width: '100%', maxWidth: '580px', margin: '0 auto' }}>
      <div className="current-order-card" style={{ padding: '28px 20px', borderRadius: '22px' }}>
        {/* Header */}
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            borderBottom: '1.5px solid var(--border, #e2e8f0)',
            paddingBottom: '16px',
            marginBottom: '20px',
            gap: '12px',
          }}
        >
          <div>
            <div
              style={{
                fontSize: '11.5px',
                fontWeight: 800,
                color: 'var(--text-muted, #64748b)',
                textTransform: 'uppercase',
                letterSpacing: '0.6px',
              }}
            >
              Customer Profile
            </div>
            <h1 className="current-order-title" style={{ fontSize: '22px', marginTop: '2px', color: 'var(--text-main, #0f172a)' }}>
              My Account
            </h1>
          </div>

          <button
            type="button"
            className="btn-view-active-order"
            style={{
              color: 'var(--text-main, #0f172a)',
              background: 'var(--bg-card-subtle, #f8fafc)',
              borderColor: 'var(--border, #e2e8f0)',
              display: 'inline-flex',
              alignItems: 'center',
              gap: '6px',
              padding: '8px 14px',
              fontSize: '13px',
              borderRadius: '10px',
              fontWeight: 700,
              cursor: 'pointer',
              border: '1px solid var(--border, #e2e8f0)',
            }}
            onClick={onBackToMenu}
          >
            <HiOutlineArrowLeft size={15} />
            <span>Back to Menu</span>
          </button>
        </div>

        {/* Success Toast */}
        {successMessage && (
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '8px',
              padding: '10px 14px',
              background: '#ecfdf5',
              border: '1px solid #a7f3d0',
              borderRadius: '12px',
              color: '#065f46',
              fontSize: '13.5px',
              fontWeight: 700,
              marginBottom: '16px',
            }}
          >
            <HiCheckCircle size={18} color="#059669" />
            <span>{successMessage}</span>
          </div>
        )}

        {/* Customer Avatar & Hero */}
        <div style={{ textAlign: 'center', marginBottom: '22px' }}>
          <div
            style={{
              width: '76px',
              height: '76px',
              borderRadius: '50%',
              background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
              color: 'white',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              margin: '0 auto 12px',
              boxShadow: '0 8px 22px rgba(16, 185, 129, 0.35)',
            }}
          >
            <HiUser size={38} color="#ffffff" />
          </div>

          <h2
            style={{
              fontFamily: 'var(--font-display, inherit)',
              fontSize: '21px',
              fontWeight: 800,
              color: 'var(--text-main, #0f172a)',
              margin: '0 0 6px 0',
            }}
          >
            {customer.name}
          </h2>

          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '6px' }}>
            <span
              className="status-badge-lg completed"
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: '5px',
                padding: '4px 12px',
                fontSize: '12px',
                fontWeight: 700,
                borderRadius: '999px',
                background: '#ecfdf5',
                color: '#047857',
                border: '1px solid #a7f3d0',
              }}
            >
              <HiCheckBadge size={15} color="#10b981" />
              <span>Verified Customer</span>
            </span>
          </div>
        </div>

        {/* Customer Details / Edit Mode */}
        {isEditing ? (
          <form
            onSubmit={handleSaveProfile}
            style={{
              background: 'var(--bg-card-subtle, #f8fafc)',
              borderRadius: '16px',
              padding: '18px 16px',
              marginBottom: '24px',
              border: '1px solid var(--border, #e2e8f0)',
            }}
          >
            <div style={{ fontSize: '13px', fontWeight: 800, color: 'var(--text-main, #0f172a)', marginBottom: '14px', display: 'flex', alignItems: 'center', gap: '6px' }}>
              <HiPencilSquare size={16} color="#10b981" />
              <span>Edit Personal Details</span>
            </div>

            {errorMessage && (
              <div
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  gap: '8px',
                  padding: '9px 12px',
                  background: '#fef2f2',
                  border: '1px solid #fecaca',
                  borderRadius: '10px',
                  color: '#b91c1c',
                  fontSize: '13px',
                  fontWeight: 600,
                  marginBottom: '12px',
                }}
              >
                <HiExclamationTriangle size={17} color="#dc2626" />
                <span>{errorMessage}</span>
              </div>
            )}

            {/* Edit Full Name */}
            <div style={{ marginBottom: '14px' }}>
              <label
                htmlFor="account-edit-name"
                style={{
                  display: 'block',
                  fontSize: '12.5px',
                  fontWeight: 700,
                  color: 'var(--text-muted, #64748b)',
                  marginBottom: '6px',
                }}
              >
                Full Name
              </label>
              <div style={{ position: 'relative', display: 'flex', alignItems: 'center' }}>
                <span
                  style={{
                    position: 'absolute',
                    left: '12px',
                    color: 'var(--text-muted, #94a3b8)',
                    display: 'flex',
                    alignItems: 'center',
                  }}
                >
                  <HiUser size={16} />
                </span>
                <input
                  id="account-edit-name"
                  type="text"
                  value={editName}
                  onChange={(e) => setEditName(e.target.value)}
                  placeholder="Enter full name"
                  style={{
                    width: '100%',
                    padding: '10px 12px 10px 36px',
                    borderRadius: '10px',
                    border: '1.5px solid var(--border, #cbd5e1)',
                    fontSize: '14.5px',
                    fontWeight: 600,
                    outline: 'none',
                    boxSizing: 'border-box',
                    background: '#ffffff',
                    color: '#0f172a',
                  }}
                />
              </div>
            </div>

            {/* Edit Phone Number */}
            <div style={{ marginBottom: '18px' }}>
              <label
                htmlFor="account-edit-phone"
                style={{
                  display: 'block',
                  fontSize: '12.5px',
                  fontWeight: 700,
                  color: 'var(--text-muted, #64748b)',
                  marginBottom: '6px',
                }}
              >
                Phone Number
              </label>
              <div style={{ position: 'relative', display: 'flex', alignItems: 'center' }}>
                <span
                  style={{
                    position: 'absolute',
                    left: '12px',
                    color: 'var(--text-muted, #94a3b8)',
                    display: 'flex',
                    alignItems: 'center',
                  }}
                >
                  <HiOutlinePhone size={16} />
                </span>
                <input
                  id="account-edit-phone"
                  type="tel"
                  value={editPhone}
                  onChange={(e) => setEditPhone(e.target.value)}
                  placeholder="Enter phone number"
                  style={{
                    width: '100%',
                    padding: '10px 12px 10px 36px',
                    borderRadius: '10px',
                    border: '1.5px solid var(--border, #cbd5e1)',
                    fontSize: '14.5px',
                    fontWeight: 600,
                    outline: 'none',
                    boxSizing: 'border-box',
                    background: '#ffffff',
                    color: '#0f172a',
                  }}
                />
              </div>
            </div>

            {/* Save & Cancel Buttons */}
            <div style={{ display: 'flex', gap: '10px', width: '100%' }}>
              <button
                type="submit"
                disabled={isSaving}
                style={{
                  flex: 1,
                  minHeight: '44px',
                  padding: '10px 16px',
                  borderRadius: '12px',
                  background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
                  color: '#ffffff',
                  border: 'none',
                  fontSize: '14px',
                  fontWeight: 700,
                  cursor: isSaving ? 'not-allowed' : 'pointer',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: '6px',
                  opacity: isSaving ? 0.75 : 1,
                  boxShadow: '0 4px 12px rgba(16, 185, 129, 0.3)',
                }}
              >
                <HiCheck size={17} />
                <span>{isSaving ? 'Saving...' : 'Save Changes'}</span>
              </button>

              <button
                type="button"
                onClick={handleCancelEdit}
                disabled={isSaving}
                style={{
                  minHeight: '44px',
                  padding: '10px 16px',
                  borderRadius: '12px',
                  background: '#ffffff',
                  color: 'var(--text-muted, #64748b)',
                  border: '1.5px solid var(--border, #cbd5e1)',
                  fontSize: '14px',
                  fontWeight: 700,
                  cursor: isSaving ? 'not-allowed' : 'pointer',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: '6px',
                }}
              >
                <HiXMark size={17} />
                <span>Cancel</span>
              </button>
            </div>
          </form>
        ) : (
          <div
            className="current-order-totals"
            style={{
              padding: '18px',
              marginBottom: '24px',
              borderRadius: '16px',
              background: 'var(--bg-card-subtle, #f8fafc)',
              border: '1px solid var(--border, #e2e8f0)',
            }}
          >
            {/* Full Name */}
            <div
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                padding: '10px 0',
                borderBottom: '1px solid var(--border, #e2e8f0)',
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                <HiUser size={16} color="#64748b" />
                <span style={{ fontSize: '13.5px', color: 'var(--text-muted, #64748b)', fontWeight: 600 }}>
                  Full Name:
                </span>
              </div>
              <span style={{ fontSize: '15px', color: 'var(--text-main, #0f172a)', fontWeight: 800 }}>
                {customer.name}
              </span>
            </div>

            {/* Phone Number */}
            <div
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                padding: '12px 0',
                borderBottom: '1px solid var(--border, #e2e8f0)',
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                <HiOutlinePhone size={16} color="#10b981" />
                <span style={{ fontSize: '13.5px', color: 'var(--text-muted, #64748b)', fontWeight: 600 }}>
                  Phone Number:
                </span>
              </div>
              <span style={{ fontSize: '15px', color: 'var(--text-main, #0f172a)', fontWeight: 800, letterSpacing: '0.4px' }}>
                {customer.phone}
              </span>
            </div>

            {/* Ordering Mode / Table */}
            <div
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                padding: '12px 0',
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
                <HiOutlineBuildingStorefront size={16} color="#64748b" />
                <span style={{ fontSize: '13.5px', color: 'var(--text-muted, #64748b)', fontWeight: 600 }}>
                  Order Mode:
                </span>
              </div>
              <span
                style={{
                  fontSize: '14.5px',
                  color: isTakeaway ? '#059669' : 'var(--primary-hover, #047857)',
                  fontWeight: 800,
                }}
              >
                {isTakeaway ? 'Takeaway (Self-Pickup)' : `${tableNameDisplay || 'Dine-In Table'} ${tableId ? `(#${tableId})` : ''}`}
              </span>
            </div>

            {/* Edit Profile Button Trigger */}
            <div style={{ marginTop: '12px', paddingTop: '12px', borderTop: '1px dashed var(--border, #e2e8f0)', textAlign: 'right' }}>
              <button
                type="button"
                onClick={handleStartEdit}
                style={{
                  background: 'none',
                  border: 'none',
                  color: '#059669',
                  fontSize: '13px',
                  fontWeight: 700,
                  cursor: 'pointer',
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: '6px',
                  padding: '4px 8px',
                  borderRadius: '6px',
                  transition: 'background 0.15s ease',
                }}
              >
                <HiPencilSquare size={16} />
                <span>Edit Profile</span>
              </button>
            </div>
          </div>
        )}

        {/* Action Buttons: Sign Out & Continue to Menu */}
        <div
          className="account-actions-group"
          style={{
            display: 'flex',
            flexDirection: 'column',
            gap: '12px',
            width: '100%',
            boxSizing: 'border-box',
          }}
        >
          {/* Sign Out Button */}
          <button
            type="button"
            className="account-btn account-btn-signout"
            onClick={onLogout}
            style={{
              width: '100%',
              minHeight: '48px',
              padding: '13px 20px',
              borderRadius: '14px',
              fontSize: '15px',
              fontWeight: 700,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: '10px',
              background: 'linear-gradient(135deg, #ef4444 0%, #dc2626 100%)',
              color: '#ffffff',
              border: 'none',
              boxShadow: '0 4px 14px rgba(239, 68, 68, 0.3)',
              cursor: 'pointer',
              transition: 'transform 0.15s ease, box-shadow 0.15s ease',
              boxSizing: 'border-box',
            }}
          >
            <HiArrowRightOnRectangle size={20} />
            <span>Sign Out</span>
          </button>

          {/* Continue to Menu Button */}
          <button
            type="button"
            className="account-btn account-btn-menu"
            onClick={onBackToMenu}
            style={{
              width: '100%',
              minHeight: '48px',
              padding: '13px 20px',
              borderRadius: '14px',
              fontSize: '15px',
              fontWeight: 700,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: '10px',
              background: 'var(--bg-card-subtle, #f8fafc)',
              color: 'var(--text-main, #0f172a)',
              border: '1.5px solid var(--border, #e2e8f0)',
              boxShadow: '0 2px 8px rgba(0, 0, 0, 0.04)',
              cursor: 'pointer',
              transition: 'transform 0.15s ease, background 0.15s ease',
              boxSizing: 'border-box',
              margin: 0,
            }}
          >
            <HiOutlineSparkles size={20} color="#10b981" />
            <span>Continue to Food Menu</span>
          </button>
        </div>
      </div>
    </div>
  );
}
