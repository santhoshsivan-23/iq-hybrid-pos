import React from 'react';
import { Utensils, LogIn } from 'lucide-react';

interface TableOccupiedViewProps {
  tableNameDisplay: string;
  onOpenLogin: () => void;
}

export const TableOccupiedView: React.FC<TableOccupiedViewProps> = ({
  tableNameDisplay,
  onOpenLogin,
}) => {
  return (
    <div className="table-status-hero-card animate-fade-in" style={{ maxWidth: '440px', margin: '32px auto 24px' }}>
      <div className="table-status-icon-lg occupied">
        <Utensils size={32} />
      </div>
      <h2 className="table-status-title-lg">{tableNameDisplay} is currently occupied.</h2>
      <p className="table-status-desc-lg">
        An active dining session is already in progress on this table.
        <br />
        Please log in to continue this existing order or add more dishes.
      </p>
      <button
        className="submit-btn"
        style={{ maxWidth: '260px', margin: '16px auto 0', display: 'flex', alignItems: 'center', justifyContent: 'center', gap: '8px' }}
        onClick={onOpenLogin}
      >
        <LogIn size={18} />
        <span>Log In to Continue</span>
      </button>
    </div>
  );
};

export default TableOccupiedView;
