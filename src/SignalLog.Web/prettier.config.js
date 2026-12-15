// Prettier formats every file of the web UI (docs/standards/typescript.md); the job web of ci.yml runs the check.
/** @type {import('prettier').Config} */
const config = {
  printWidth: 120,
  singleQuote: true,
  // Git checks the files out with CRLF on Windows (core.autocrlf) and stores them with LF
  endOfLine: 'auto',
};

export default config;
