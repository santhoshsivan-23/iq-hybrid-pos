import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './index.css';
import RootRouter from './RootRouter';

const rootElement = document.getElementById('root');
if (rootElement) {
  createRoot(rootElement).render(
    <StrictMode>
      <RootRouter />
    </StrictMode>
  );
}
