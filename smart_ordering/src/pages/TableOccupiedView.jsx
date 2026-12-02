import React from 'react';
import { MdTableRestaurant } from 'react-icons/md';
import { HiOutlineArrowRightOnRectangle } from 'react-icons/hi2';

export default function TableOccupiedView({
  tableNameDisplay,
  onOpenLogin,
}) {
  return (
    <div className="table-status-hero-card">
      <div className="table-status-icon-lg occupied">
        <MdTableRestaurant size={42} />
      </div>
      <h2 className="table-status-title-lg">{tableNameDisplay} is currently occupied.</h2>
      <p className="table-status-desc-lg">
        Please login to continue
        <br />
        the existing table order.
      </p>
      <button
        className="submit-btn"
        style={{
          maxWidth: '260px',
          margin: '0 auto',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          gap: '8px',
        }}
        onClick={onOpenLogin}
      >
        <HiOutlineArrowRightOnRectangle size={18} />
        <span>Login</span>
      </button>
    </div>
  );
}
