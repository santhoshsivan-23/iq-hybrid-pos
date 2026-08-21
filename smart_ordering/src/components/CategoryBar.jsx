import React from 'react';

function getCategoryIcon(name = '') {
  const lower = name.toLowerCase();
  if (lower.includes('pizza')) return '🍕';
  if (lower.includes('burger')) return '🍔';
  if (lower.includes('drink') || lower.includes('beverage') || lower.includes('coffee') || lower.includes('tea') || lower.includes('shake')) return '🥤';
  if (lower.includes('combo') || lower.includes('meal')) return '🍱';
  if (lower.includes('salad') || lower.includes('diet')) return '🥗';
  if (lower.includes('dessert') || lower.includes('cake') || lower.includes('ice cream')) return '🍰';
  if (lower.includes('pasta') || lower.includes('noodle')) return '🍝';
  if (lower.includes('snack') || lower.includes('appetizer') || lower.includes('starter') || lower.includes('fries')) return '🍟';
  if (lower.includes('soup')) return '🍲';
  if (lower.includes('rice') || lower.includes('biryani')) return '🍚';
  if (lower.includes('bread') || lower.includes('roti') || lower.includes('naan')) return '🫓';
  return '🍽️';
}

export default function CategoryBar({
  categories = [],
  selectedCategory = 'all',
  onSelectCategory,
}) {
  return (
    <div className="category-bar-wrapper">
      <div className="category-bar">
        <button
          className={`category-pill ${selectedCategory === 'all' ? 'active' : ''}`}
          onClick={() => onSelectCategory('all')}
        >
          <span>✨</span>
          <span>All Items</span>
        </button>
        {categories.map((cat) => (
          <button
            key={cat.id}
            className={`category-pill ${selectedCategory === cat.id ? 'active' : ''}`}
            onClick={() => onSelectCategory(cat.id)}
          >
            <span>{getCategoryIcon(cat.name)}</span>
            <span>{cat.name}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
