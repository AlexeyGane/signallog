// Vite builds the web UI (ADR 0022); Vitest reads the same file.
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vitest/config';

export default defineConfig({
  plugins: [react()],
  server: {
    // The fixture imports the samples from contracts/ at the root of the repository
    fs: { allow: ['../..'] },
  },
  test: {
    environment: 'jsdom',
  },
});
