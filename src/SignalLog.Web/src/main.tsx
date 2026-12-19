import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './App';
import { createQueryApi } from './queryApi';
import './app.css';

const root = document.getElementById('root');
if (!root) throw new Error('The page has no element with the id "root".');

// The build fails without VITE_QUERY_URL (vite.config.ts); npm run dev takes it from .env.development
const api = createQueryApi(import.meta.env.VITE_QUERY_URL, (input, init) => fetch(input, init));
createRoot(root).render(
  <StrictMode>
    <App api={api} />
  </StrictMode>,
);
