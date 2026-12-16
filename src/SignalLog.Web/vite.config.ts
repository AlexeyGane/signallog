// Vite builds the web UI (ADR 0022); Vitest reads the same file.
import react from '@vitejs/plugin-react';
import type { Plugin } from 'vite';
import { defineConfig } from 'vitest/config';

// web.yml passes the commit that it builds (ADR 0023); a build without it, on a developer machine, is dev
const commit = process.env['VITE_BUILD_COMMIT'] ?? 'dev';
if (commit !== 'dev' && !/^[0-9a-f]{40}$/.test(commit)) {
  throw new Error(`VITE_BUILD_COMMIT must be a full commit SHA, but it is '${commit}'.`);
}

/**
 * Gives a build its version: the page reads the commit from import.meta.env, index.html names it in a meta tag, and
 * version.json at the root of the site holds it with the build time, for web.yml to check what the site serves.
 */
function buildVersion(): Plugin {
  return {
    name: 'signallog-build-version',
    config: () => ({ define: { 'import.meta.env.VITE_BUILD_COMMIT': JSON.stringify(commit) } }),
    transformIndexHtml: () => [{ tag: 'meta', attrs: { name: 'build', content: commit }, injectTo: 'head' }],
    generateBundle() {
      const version = { commit, builtAt: new Date().toISOString() };
      this.emitFile({ type: 'asset', fileName: 'version.json', source: `${JSON.stringify(version, null, 2)}\n` });
    },
  };
}

export default defineConfig({
  plugins: [react(), buildVersion()],
  server: {
    // The fixture imports the samples from contracts/ at the root of the repository
    fs: { allow: ['../..'] },
  },
  test: {
    environment: 'jsdom',
  },
});
