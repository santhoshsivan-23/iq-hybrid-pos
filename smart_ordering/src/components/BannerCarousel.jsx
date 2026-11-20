import React, { useState, useEffect, useRef } from 'react';
import { HiChevronLeft, HiChevronRight } from 'react-icons/hi2';

export default function BannerCarousel({ banners = [] }) {
  const [currentIndex, setCurrentIndex] = useState(0);
  const timerRef = useRef(null);

  // Auto-scroll every 3 seconds
  useEffect(() => {
    if (banners.length <= 1) return;

    timerRef.current = setInterval(() => {
      setCurrentIndex((prev) => (prev + 1) % banners.length);
    }, 3000);

    return () => {
      if (timerRef.current) clearInterval(timerRef.current);
    };
  }, [banners.length]);

  const resetInterval = () => {
    if (timerRef.current) clearInterval(timerRef.current);
    if (banners.length > 1) {
      timerRef.current = setInterval(() => {
        setCurrentIndex((prev) => (prev + 1) % banners.length);
      }, 3000);
    }
  };

  const handlePrev = (e) => {
    e.stopPropagation();
    if (banners.length <= 1) return;
    resetInterval();
    setCurrentIndex((prev) => (prev - 1 + banners.length) % banners.length);
  };

  const handleNext = (e) => {
    e.stopPropagation();
    if (banners.length <= 1) return;
    resetInterval();
    setCurrentIndex((prev) => (prev + 1) % banners.length);
  };

  // If no banners uploaded yet, display default promo banner (mirroring design reference)
  if (!banners || banners.length === 0) {
    return (
      <div
        className="banner-carousel-wrapper"
        style={{
          background: 'linear-gradient(135deg, #e5f6e0 0%, #d8f0d2 100%)',
          borderRadius: '20px',
          padding: '20px 22px',
          position: 'relative',
          overflow: 'hidden',
          border: '1px solid #cce8c5',
          boxShadow: '0 6px 20px rgba(0, 0, 0, 0.05)',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          minHeight: '150px',
        }}
      >
        <div style={{ zIndex: 2, maxWidth: '65%' }}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 800,
              color: '#166534',
              textTransform: 'uppercase',
              letterSpacing: '0.6px',
              marginBottom: '4px',
            }}
          >
            Special Offer
          </div>
          <div
            style={{
              fontSize: '32px',
              fontWeight: 900,
              color: '#0f172a',
              lineHeight: 1.1,
              letterSpacing: '-0.5px',
            }}
          >
            40% OFF
          </div>
          <div
            style={{
              fontSize: '13px',
              fontWeight: 600,
              color: '#475569',
              marginTop: '4px',
              marginBottom: '14px',
            }}
          >
            On your first order
          </div>
          <button
            type="button"
            style={{
              background: '#0f172a',
              color: '#ffffff',
              border: 'none',
              borderRadius: '999px',
              padding: '7px 18px',
              fontSize: '12.5px',
              fontWeight: 800,
              cursor: 'pointer',
              boxShadow: '0 4px 10px rgba(0, 0, 0, 0.15)',
            }}
          >
            Order Now
          </button>
        </div>

        <div
          style={{
            fontSize: '76px',
            lineHeight: 1,
            zIndex: 1,
            transform: 'rotate(-4deg) translateY(4px)',
            filter: 'drop-shadow(0 8px 16px rgba(0, 0, 0, 0.15))',
          }}
        >
          🍔
        </div>
      </div>
    );
  }

  return (
    <div
      className="banner-carousel-wrapper"
      style={{
        position: 'relative',
        width: '100%',
        height: '170px',
        borderRadius: '20px',
        overflow: 'hidden',
        boxShadow: '0 8px 24px rgba(0, 0, 0, 0.08)',
        background: '#f1f5f9',
      }}
    >
      {/* Smooth Horizontal Sliding Track */}
      <div
        className="banner-slider-track"
        style={{
          display: 'flex',
          width: '100%',
          height: '100%',
          transform: `translateX(-${currentIndex * 100}%)`,
          transition: 'transform 0.55s cubic-bezier(0.25, 1, 0.5, 1)',
          willChange: 'transform',
        }}
      >
        {banners.map((banner, idx) => (
          <div
            key={banner.id || idx}
            style={{
              minWidth: '100%',
              width: '100%',
              height: '100%',
              position: 'relative',
              flexShrink: 0,
            }}
          >
            <img
              src={banner.full_url || banner.image_url}
              alt={banner.title || `Banner ${idx + 1}`}
              style={{
                width: '100%',
                height: '100%',
                objectFit: 'cover',
                display: 'block',
              }}
            />
            {banner.title && (
              <div
                style={{
                  position: 'absolute',
                  bottom: 0,
                  left: 0,
                  right: 0,
                  background: 'linear-gradient(0deg, rgba(0, 0, 0, 0.75) 0%, transparent 100%)',
                  padding: '24px 16px 12px',
                  color: '#ffffff',
                  fontSize: '14px',
                  fontWeight: 700,
                }}
              >
                {banner.title}
              </div>
            )}
          </div>
        ))}
      </div>

      {/* Navigation Arrows (Visible when multiple banners exist) */}
      {banners.length > 1 && (
        <>
          <button
            type="button"
            onClick={handlePrev}
            style={{
              position: 'absolute',
              top: '50%',
              left: '10px',
              transform: 'translateY(-50%)',
              width: '32px',
              height: '32px',
              borderRadius: '50%',
              background: 'rgba(255, 255, 255, 0.85)',
              border: 'none',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              cursor: 'pointer',
              boxShadow: '0 2px 8px rgba(0, 0, 0, 0.2)',
              color: '#0f172a',
              zIndex: 3,
            }}
            aria-label="Previous Banner"
          >
            <HiChevronLeft size={18} />
          </button>

          <button
            type="button"
            onClick={handleNext}
            style={{
              position: 'absolute',
              top: '50%',
              right: '10px',
              transform: 'translateY(-50%)',
              width: '32px',
              height: '32px',
              borderRadius: '50%',
              background: 'rgba(255, 255, 255, 0.85)',
              border: 'none',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              cursor: 'pointer',
              boxShadow: '0 2px 8px rgba(0, 0, 0, 0.2)',
              color: '#0f172a',
              zIndex: 3,
            }}
            aria-label="Next Banner"
          >
            <HiChevronRight size={18} />
          </button>

          {/* Dots Indicator */}
          <div
            style={{
              position: 'absolute',
              bottom: '8px',
              left: '50%',
              transform: 'translateX(-50%)',
              display: 'flex',
              gap: '6px',
              zIndex: 3,
            }}
          >
            {banners.map((_, idx) => (
              <span
                key={idx}
                onClick={(e) => {
                  e.stopPropagation();
                  resetInterval();
                  setCurrentIndex(idx);
                }}
                style={{
                  width: currentIndex === idx ? '18px' : '6px',
                  height: '6px',
                  borderRadius: '999px',
                  background: currentIndex === idx ? '#ffffff' : 'rgba(255, 255, 255, 0.5)',
                  cursor: 'pointer',
                  transition: 'all 0.25s ease',
                  boxShadow: '0 1px 3px rgba(0,0,0,0.3)',
                }}
              />
            ))}
          </div>
        </>
      )}
    </div>
  );
}
