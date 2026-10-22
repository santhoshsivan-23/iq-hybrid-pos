/**
 * Formats a numeric value into currency format (e.g., ₹150.00)
 */
export function formatCurrency(amount: number | string | undefined | null, symbol = '₹'): string {
  const num = typeof amount === 'number' ? amount : parseFloat(String(amount || 0));
  if (isNaN(num)) return `${symbol}0.00`;
  return `${symbol}${num.toFixed(2)}`;
}

/**
 * Formats dates into human-readable format
 */
export function formatDateTime(dateInput: any): string {
  if (!dateInput) return '—';
  
  // Handle Firestore Timestamp
  if (dateInput?.toDate && typeof dateInput.toDate === 'function') {
    return dateInput.toDate().toLocaleString();
  }

  // Handle ISO string or number
  const d = new Date(dateInput);
  if (isNaN(d.getTime())) return '—';
  return d.toLocaleString();
}

/**
 * Extracts initials from username (e.g., "John Doe" -> "JD", "admin" -> "AD")
 */
export function getInitials(name: string): string {
  if (!name) return 'IQ';
  const clean = name.trim();
  const parts = clean.split(' ');
  if (parts.length >= 2) {
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }
  return clean.substring(0, 2).toUpperCase();
}
