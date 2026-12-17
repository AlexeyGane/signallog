// Generates the TypeScript types of the contracts from contracts/schemas (ADR 0022: the schema is the only source).
// With --check it writes nothing and fails when a generated file is not current, as CI runs it.
import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFromFile } from 'json-schema-to-typescript';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const contracts = [
  {
    schema: path.join(root, 'contracts', 'schemas', 'price-tick', 'v1.json'),
    output: path.join(root, 'src', 'SignalLog.Web', 'src', 'contracts', 'price-tick-v1.ts'),
  },
  {
    schema: path.join(root, 'contracts', 'schemas', 'query', 'latest-prices', 'v1.json'),
    output: path.join(root, 'src', 'SignalLog.Web', 'src', 'contracts', 'latest-prices-v1.ts'),
  },
  {
    schema: path.join(root, 'contracts', 'schemas', 'query', 'bars', 'v1.json'),
    output: path.join(root, 'src', 'SignalLog.Web', 'src', 'contracts', 'bars-v1.ts'),
  },
];
const banner = [
  '// Generated from contracts/schemas by scripts/generate-contracts.mjs; do not edit.',
  '// Run: npm run contracts',
].join('\n');
const check = process.argv.includes('--check');

let stale = 0;
for (const { schema, output } of contracts) {
  const generated = await compileFromFile(schema, {
    bannerComment: banner,
    cwd: path.dirname(schema),
    style: { singleQuote: true },
  });
  const current = await readFile(output, 'utf8').catch(() => '');
  // Git may check the file out with CRLF on Windows; compare the text, not the line endings
  if (current.replaceAll('\r\n', '\n') === generated) continue;
  if (check) {
    console.error(`${path.relative(root, output)} is not current: run npm run contracts`);
    stale++;
  } else {
    await writeFile(output, generated);
    console.log(`wrote ${path.relative(root, output)}`);
  }
}
process.exitCode = stale === 0 ? 0 : 1;
