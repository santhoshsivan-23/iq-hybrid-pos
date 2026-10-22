import React from 'react';
import { Category } from '@/types';
import { Sparkles } from 'lucide-react';

function getCategoryIcon(name = ''): string {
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

interface CategoryBarProps {
  categories?: Category[];
  selectedCategory?: string;
  onSelectCategory: (id: string) => void;
  categoryCounts?: Record<string, number>;
}

export const CategoryBar: React.FC<CategoryBarProps> = ({
  categories = [],
  selectedCategory = 'all',
  onSelectCategory,
  categoryCounts = {},
}) => {
  return (
    <div className="category-bar-wrapper">
      <div className="category-bar">
        {/* All Items Pill */}
        <button
          className={`category-pill ${selectedCategory === 'all' ? 'active' : ''}`}
          onClick={() => onSelectCategory('all')}
        >
          <Sparkles size={16} style={{ color: selectedCategory === 'all' ? '#10b981' : '#f59e0b' }} />
          <span>All Items</span>
          {categoryCounts['all'] !== undefined && (
            <span style={{ fontSize: '11px', opacity: 0.75, marginLeft: '4px' }}>
              ({categoryCounts['all']})
            </span>
          )}
        </button>

        {/* Specific Category Pills */}
        {categories.map((cat) => {
          const count = categoryCounts[cat.id];
          return (
            <button
              key={cat.id}
              className={`category-pill ${selectedCategory === cat.id ? 'active' : ''}`}
              onClick={() => onSelectCategory(cat.id)}
            >
              <span>{getCategoryIcon(cat.name)}</span>
              <span>{cat.name}</span>
              {count !== undefined && (
                <span style={{ fontSize: '11px', opacity: 0.75, marginLeft: '4px' }}>
                  ({count})
                </span>
              )}
            </button>
          );
        })}
      </div>
    </div>
  );
};

export default CategoryBar;
