import React from 'react';
import LandingView from './LandingView';

export default function TableAvailableView({
  landingImageUrl = '',
  logoUrl = '',
  tableNameDisplay = '',
  onStartNewOrder,
}) {
  return (
    <LandingView
      landingImageUrl={landingImageUrl}
      logoUrl={logoUrl}
      isTakeaway={false}
      tableNameDisplay={tableNameDisplay}
      onStartOrder={onStartNewOrder}
    />
  );
}
