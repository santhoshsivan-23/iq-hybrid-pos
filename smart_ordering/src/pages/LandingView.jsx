import React, { useEffect } from 'react';
import { HiArrowRight, HiOutlineShoppingBag } from 'react-icons/hi2';
import { resetPageScroll } from '../utils/scroll';

export default function LandingView({
  landingImageUrl,
  logoUrl,
  isTakeaway = false,
  tableNameDisplay = '',
  onStartOrder,
}) {
  useEffect(() => {
    resetPageScroll();
  }, []);
  return (
    <div
      className="landing-screen-wrapper"
      style={{
        position: 'relative',
        minHeight: '100vh',
        minHeight: '100dvh',
        width: '100%',
        margin: 0,
        padding: 0,
        display: 'flex',
        flexDirection: 'column',
        justifyContent: 'space-between',
        backgroundImage: landingImageUrl
          ? `url("${landingImageUrl}")`
          : 'linear-gradient(135deg, #064e3b 0%, #0f172a 100%)',
        backgroundSize: 'cover',
        backgroundPosition: 'center center',
        backgroundRepeat: 'no-repeat',
        color: '#ffffff',
        overflow: 'hidden',
      }}
    >
      {/* Explicit full-bleed background image element ensuring 100% viewport coverage with zero gaps */}
      {landingImageUrl && (
        <img
          src={landingImageUrl}
          alt="Landing Hero"
          className="landing-bg-img"
          style={{
            position: 'absolute',
            inset: 0,
            width: '100%',
            height: '100%',
            objectFit: 'cover',
            objectPosition: 'center',
            zIndex: 0,
            pointerEvents: 'none',
          }}
        />
      )}

      {/* Dark gradient backdrop overlay for contrast */}
      <div
        style={{
          position: 'absolute',
          inset: 0,
          background:
            'linear-gradient(180deg, rgba(15, 23, 42, 0.35) 0%, rgba(15, 23, 42, 0.5) 45%, rgba(15, 23, 42, 0.88) 100%)',
          zIndex: 1,
        }}
      />

      {/* Content wrapper sitting above overlay */}
      <div
        style={{
          position: 'relative',
          zIndex: 2,
          display: 'flex',
          flexDirection: 'column',
          justifyContent: 'space-between',
          minHeight: '100vh',
          minHeight: '100dvh',
          padding: '0 24px 44px',
          boxSizing: 'border-box',
        }}
      >
        {/* ── Top 20% Reserved Section & Business Logo (immediately below/within top 20%) ── */}
        <div
          className="landing-top-reserved"
          style={{
            height: '20vh',
            display: 'flex',
            alignItems: 'flex-end',
            justifyContent: 'center',
            width: '100%',
          }}
        >
          {logoUrl ? (
            <div
              className="landing-logo-container"
              style={{
                width: '100%',
                display: 'flex',
                justifyContent: 'center',
                alignItems: 'center',
              }}
            >
              <img
                src={logoUrl}
                alt="Restaurant Logo"
                className="landing-logo-img"
                style={{
                  maxHeight: '75px',
                  maxWidth: 'min(240px, 75vw)',
                  objectFit: 'contain',
                  borderRadius: '20px',
                  padding: '6px 16px',
                  background: 'rgba(255, 255, 255, 0.95)',
                  boxShadow: '0 8px 24px rgba(0, 0, 0, 0.22)',
                  backdropFilter: 'blur(8px)',
                  border: '1.5px solid rgba(255, 255, 255, 0.8)',
                  display: 'inline-block',
                }}
              />
            </div>
          ) : null}
        </div>

        {/* ── Center & Bottom Section: Mode Info & Start Order ── */}
        <div style={{ maxWidth: '440px', margin: '0 auto', width: '100%', textAlign: 'center' }}>
          {/* Order Mode Badge */}
          <div style={{ marginBottom: '18px' }}>
            {isTakeaway ? (
              <span
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: '8px',
                  padding: '6px 18px',
                  borderRadius: '999px',
                  background: 'rgba(16, 185, 129, 0.25)',
                  border: '1.5px solid rgba(52, 211, 153, 0.75)',
                  color: '#a7f3d0',
                  fontSize: '13px',
                  fontWeight: '800',
                  letterSpacing: '0.5px',
                  textTransform: 'uppercase',
                  backdropFilter: 'blur(10px)',
                  boxShadow: '0 4px 16px rgba(0, 0, 0, 0.2)',
                }}
              >
                <span
                  style={{
                    width: '8px',
                    height: '8px',
                    borderRadius: '50%',
                    background: '#34d399',
                    boxShadow: '0 0 8px #34d399',
                  }}
                />
                Takeaway Self-Ordering
              </span>
            ) : (
              <span
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: '8px',
                  padding: '6px 18px',
                  borderRadius: '999px',
                  background: 'rgba(245, 158, 11, 0.25)',
                  border: '1.5px solid rgba(251, 191, 36, 0.75)',
                  color: '#fef3c7',
                  fontSize: '13px',
                  fontWeight: '800',
                  letterSpacing: '0.5px',
                  textTransform: 'uppercase',
                  backdropFilter: 'blur(10px)',
                  boxShadow: '0 4px 16px rgba(0, 0, 0, 0.2)',
                }}
              >
                <span
                  style={{
                    width: '8px',
                    height: '8px',
                    borderRadius: '50%',
                    background: '#fbbf24',
                    boxShadow: '0 0 8px #fbbf24',
                  }}
                />
                {tableNameDisplay ? `Dine-In • ${tableNameDisplay}` : 'Dine-In Table'}
              </span>
            )}
          </div>

          <h1
            style={{
              fontSize: '32px',
              fontWeight: '800',
              lineHeight: 1.2,
              letterSpacing: '-0.5px',
              marginBottom: '10px',
              textShadow: '0 2px 14px rgba(0, 0, 0, 0.6)',
            }}
          >
            Delicious Food, Straight to You
          </h1>

          <p
            style={{
              fontSize: '15px',
              color: '#e2e8f0',
              lineHeight: 1.5,
              marginBottom: '28px',
              textShadow: '0 1px 8px rgba(0, 0, 0, 0.5)',
            }}
          >
            Explore our curated menu, customize your favorite dishes, and order directly from your table.
          </p>

          {/* Start Order Button */}
          <button
            type="button"
            onClick={onStartOrder}
            style={{
              width: '100%',
              padding: '16px 28px',
              borderRadius: '16px',
              background: 'linear-gradient(135deg, #10b981 0%, #059669 100%)',
              color: '#ffffff',
              fontSize: '17px',
              fontWeight: '800',
              border: 'none',
              boxShadow: '0 10px 25px rgba(16, 185, 129, 0.45), 0 2px 6px rgba(0, 0, 0, 0.2)',
              cursor: 'pointer',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: '10px',
              transition: 'transform 0.15s ease, box-shadow 0.15s ease',
            }}
            onMouseDown={(e) => (e.currentTarget.style.transform = 'scale(0.98)')}
            onMouseUp={(e) => (e.currentTarget.style.transform = 'scale(1)')}
          >
            <span>Start Order</span>
            <HiArrowRight size={22} />
          </button>

          <div
            style={{
              marginTop: '14px',
              fontSize: '12px',
              color: '#cbd5e1',
              letterSpacing: '0.3px',
              textShadow: '0 1px 4px rgba(0, 0, 0, 0.6)',
            }}
          >
            Fast & contactless • No app download required
          </div>
        </div>
      </div>
    </div>
  );
}
