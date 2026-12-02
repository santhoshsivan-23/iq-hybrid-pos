import React, { useRef } from 'react';

export default function CategoryBar({
  categories = [],
  selectedCategory = 'all',
  onSelectCategory,
}) {
  const listRef = useRef(null);

  const scrollCategories = () => {
    if (!listRef.current) return;
    const { scrollLeft, scrollWidth, clientWidth } = listRef.current;
    if (scrollLeft + clientWidth >= scrollWidth - 15) {
      listRef.current.scrollTo({ left: 0, behavior: 'smooth' });
    } else {
      listRef.current.scrollBy({ left: 250, behavior: 'smooth' });
    }
  };

  return (
    <div className="category-wrapper">
      <div className="category-list" id="categoryList" ref={listRef}>
        {/* All Items */}
        <button
          type="button"
          className={`category-item ${selectedCategory === 'all' ? 'active' : ''}`}
          onClick={() => onSelectCategory('all')}
        >
          <svg viewBox="0 0 24 24">
            <rect x="3" y="3" width="7" height="7" rx="1" />
            <rect x="14" y="3" width="7" height="7" rx="1" />
            <rect x="3" y="14" width="7" height="7" rx="1" />
            <rect x="14" y="14" width="7" height="7" rx="1" />
          </svg>
          All Items
        </button>

        {/* Dynamic Categories */}
        {categories.map((cat) => (
          <button
            key={cat.id}
            type="button"
            className={`category-item ${selectedCategory === cat.id ? 'active' : ''}`}
            onClick={() => onSelectCategory(cat.id)}
          >
            <svg viewBox="0 0 24 24">
              <path d="M20.5 13.5L11 23H3v-8l9.5-9.5a5.5 5.5 0 0 1 8 8Z" />
              <circle cx="16" cy="8" r="1" />
            </svg>
            {cat.name}
          </button>
        ))}
      </div>

      <button
        type="button"
        className="scroll-arrow"
        onClick={scrollCategories}
        aria-label="Scroll categories"
        title="Scroll categories"
      >
        ›
      </button>
    </div>
  );
}
