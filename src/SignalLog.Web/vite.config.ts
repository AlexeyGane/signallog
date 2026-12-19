// Vite builds the web UI (ADR 0022); Vitest reads the same file.
import react from '@vitejs/plugin-react';
import { loadEnv, type Plugin } from 'vite';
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

/**
 * The base URL of the Query API for a build: web.yml passes the output queryUrl of the stack, and npm run dev reads
 * .env.development. A build without it fails, so that the site never calls a wrong address (ADR 0024).
 */
function requireQueryUrl(mode: string): void {
  const queryUrl = loadEnv(mode, import.meta.dirname, 'VITE_')['VITE_QUERY_URL'] ?? '';
  // https, a host, a path without a slash at its end, and no query or fragment: the page appends /prices/latest
  if (!/^https:\/\/[^/?#]+(\/[^?#]*[^/?#])?$/.test(queryUrl)) {
    throw new Error(`VITE_QUERY_URL must be the https base URL of the Query API, but it is '${queryUrl}'.`);
  }
}

export default defineConfig(({ command, mode }) => {
  if (command === 'build') requireQueryUrl(mode);

  return {
    plugins: [react(), buildVersion()],
    server: {
      // The Query API allows only this origin (CORS), so the server stops instead of moving to another free port;
      // .vscode/launch.json opens the same address when Visual Studio starts the project.
      port: 5173,
      strictPort: true,
      // The tests import the samples from contracts/ at the root of the repository
      fs: { allow: ['../..'] },
    },
    test: {
      environment: 'jsdom',
    },
  };
});
