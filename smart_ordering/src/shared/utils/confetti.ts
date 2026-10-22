import confetti from 'canvas-confetti';

/**
 * Fires a celebratory confetti burst when an order is placed
 */
export function fireOrderCelebration(): void {
  try {
    confetti({
      particleCount: 80,
      spread: 70,
      origin: { y: 0.65 },
      colors: ['#10b981', '#3b82f6', '#f59e0b', '#ec4899', '#8b5cf6'],
    });
  } catch (err) {
    console.debug('Confetti display skipped:', err);
  }
}
