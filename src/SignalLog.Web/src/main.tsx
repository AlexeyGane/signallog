import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './App';
import { createDemoApi } from './demoApi';
import { createQueryApi } from './queryApi';
import './app.css';

const root = document.getElementById('root');
if (!root) throw new Error('The page has no element with the id "root".');

// The build fails without VITE_QUERY_URL and VITE_DEMO_URL (vite.config.ts); npm run dev takes them from
// .env.development
const api = createQueryApi(import.meta.env.VITE_QUERY_URL, (input, init) => fetch(input, init));
const demoApi = createDemoApi(import.meta.env.VITE_DEMO_URL, (input, init) => fetch(input, init));
createRoot(root).render(
  <StrictMode>
    <App api={api} demoApi={demoApi} />
  </StrictMode>,
);
