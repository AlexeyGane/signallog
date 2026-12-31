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
 * The base URLs of the Query API and the live demo API for a build: web.yml passes the outputs queryUrl and demoUrl of
 * the stack, and npm run dev reads .env.development. A build without them fails, so that the site never calls a wrong
 * address (ADR 0024).
 */
function requireApiUrls(mode: string): void {
  const env = loadEnv(mode, import.meta.dirname, 'VITE_');
  for (const [name, api] of [
    ['VITE_QUERY_URL', 'the Query API'],
    ['VITE_DEMO_URL', 'the live demo API'],
  ] as const) {
    const url = env[name] ?? '';
    // https, a host, a path without a slash at its end, and no query or fragment: the page appends the operation
    if (!/^https:\/\/[^/?#]+(\/[^?#]*[^/?#])?$/.test(url)) {
      throw new Error(`${name} must be the https base URL of ${api}, but it is '${url}'.`);
    }
  }
}

/**
 * The numbers of the live demo on the page (.env, ADR 0024): a build with a value that is not a positive number fails,
 * so that the site never goes out with it.
 */
function requireDemoNumbers(mode: string): void {
  const env = loadEnv(mode, import.meta.dirname, 'VITE_');
  for (const name of [
    'VITE_PRICE_POLL_SECONDS',
    'VITE_HEARTBEAT_SECONDS',
    'VITE_LAST_READ_DELAY_SECONDS',
    'VITE_FIRST_ANSWER_SECONDS',
    'VITE_READ_TIMEOUT_SECONDS',
    'VITE_FIRST_READ_PAUSE_SECONDS',
    'VITE_FIRST_PRICE_SECONDS',
    'VITE_WAIT_NOTICE_SECONDS',
    'VITE_PAUSE_NOTICE_SECONDS',
  ]) {
    const value = env[name] ?? '';
    if (!(Number(value) > 0 && Number.isFinite(Number(value)))) {
      throw new Error(`${name} must be a positive number of seconds, but it is '${value}'.`);
    }
  }
  for (const name of ['VITE_FIRST_READ_ATTEMPTS', 'VITE_LOG_LINES']) {
    const value = env[name] ?? '';
    if (!/^[1-9][0-9]*$/.test(value)) {
      throw new Error(`${name} must be a positive whole number, but it is '${value}'.`);
    }
  }
}

export default defineConfig(({ command, mode }) => {
  requireDemoNumbers(mode);
  if (command === 'build') requireApiUrls(mode);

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
