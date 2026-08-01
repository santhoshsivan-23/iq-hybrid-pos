-- Database Schema for Product Enhancements (Modifiers and Combo Products)

USE pos_db;

-- 1. Add product_type column to products table if not existing
ALTER TABLE products 
ADD COLUMN IF NOT EXISTS product_type ENUM('normal', 'modifier', 'combo') NOT NULL DEFAULT 'normal';

-- 2. Product Modifiers Table
CREATE TABLE IF NOT EXISTS product_modifiers (
  id          INT AUTO_INCREMENT PRIMARY KEY,
  product_id  INT NOT NULL,
  name        VARCHAR(150) NOT NULL,
  price       DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
  created_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
);

-- 3. Combo Items Table
CREATE TABLE IF NOT EXISTS combo_items (
  id              INT AUTO_INCREMENT PRIMARY KEY,
  combo_id        INT NOT NULL,
  item_product_id INT NOT NULL,
  created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (combo_id) REFERENCES products(id) ON DELETE CASCADE,
  FOREIGN KEY (item_product_id) REFERENCES products(id) ON DELETE CASCADE
);
