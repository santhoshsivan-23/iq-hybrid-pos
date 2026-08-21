import React from 'react';

export default function TableOccupiedView({
  tableNameDisplay,
  onOpenLogin,
}) {
  return (
    <div className="table-status-hero-card">
      <div className="table-status-icon-lg occupied">🍽️</div>
      <h2 className="table-status-title-lg">{tableNameDisplay} is currently occupied.</h2>
      <p className="table-status-desc-lg">
        Please login to continue
        <br />
        the existing table order.
      </p>
      <button
        className="submit-btn"
        style={{ maxWidth: '260px', margin: '0 auto' }}
        onClick={onOpenLogin}
      >
        Login
      </button>
    </div>
  );
}
