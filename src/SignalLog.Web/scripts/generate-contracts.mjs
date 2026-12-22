// Generates the TypeScript types of the contracts from contracts/schemas (ADR 0022: the schema is the only source), and
// the query parameters of the bars from contracts/openapi.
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
  {
    schema: path.join(root, 'contracts', 'schemas', 'query', 'bar-series', 'v1.json'),
    output: path.join(root, 'src', 'SignalLog.Web', 'src', 'contracts', 'bar-series-v1.ts'),
  },
  {
    schema: path.join(root, 'contracts', 'schemas', 'demo', 'status', 'v1.json'),
    output: path.join(root, 'src', 'SignalLog.Web', 'src', 'contracts', 'demo-status-v1.ts'),
  },
];
const banner = [
  '// Generated from contracts/schemas by scripts/generate-contracts.mjs; do not edit.',
  '// Run: npm run contracts',
].join('\n');
const check = process.argv.includes('--check');

// The query parameters of the bars from the OpenAPI document of the Query API, which the gateway checks requests
// against (contracts/openapi/query-v1.json), so the web UI asks only for what the gateway lets through
const openApi = path.join(root, 'contracts', 'openapi', 'query-v1.json');
const queryParameters = path.join(root, 'src', 'SignalLog.Web', 'src', 'contracts', 'query-parameters-v1.ts');

/**
 * @typedef {{ enum?: string[], default?: string | number, minimum?: number, maximum?: number, pattern?: string }}
 *   ParameterSchema
 * @typedef {{ name: string, schema: ParameterSchema }} Parameter
 * @typedef {{ paths: Record<string, { get: { parameters?: Parameter[] } }> }} OpenApiDocument
 */

/**
 * The schema of one query parameter of the bars; fails when the document does not name it.
 * @param {Parameter[]} parameters
 * @param {string} name
 * @returns {ParameterSchema}
 */
function schemaOf(parameters, name) {
  const parameter = parameters.find((candidate) => candidate.name === name);
  if (!parameter) throw new Error(`${path.relative(root, openApi)} names no parameter ${name}`);
  return parameter.schema;
}

/**
 * A value that the document must give; fails when it is missing or of another type.
 * @template {'string' | 'number'} T
 * @param {unknown} value
 * @param {T} type
 * @param {string} what
 * @returns {T extends 'string' ? string : number}
 */
function required(value, type, what) {
  if (typeof value !== type) throw new Error(`${path.relative(root, openApi)}: ${what} is not a ${type}`);
  return /** @type {T extends 'string' ? string : number} */ (value);
}

/**
 * The most instruments that the pattern of instrumentIds accepts: one, and at most n more in the group {0,n} that ends
 * the pattern. QueryOpenApiTests keeps this form.
 * @param {string} pattern
 * @returns {number}
 */
function maxInstrumentsOf(pattern) {
  const more = /\{0,([0-9]+)\}\$$/.exec(pattern)?.[1];
  if (more === undefined) throw new Error(`${path.relative(root, openApi)}: instrumentIds does not end in {0,n}$`);
  return 1 + Number(more);
}

async function generateQueryParameters() {
  /** @type {unknown} */
  const parsed = JSON.parse(await readFile(openApi, 'utf8'));
  const document = /** @type {OpenApiDocument} */ (parsed);
  const parameters = document.paths['/instruments/{instrumentId}/bars']?.get.parameters ?? [];
  const seriesParameters = document.paths['/bars']?.get.parameters ?? [];
  const instrumentIds = schemaOf(seriesParameters, 'instrumentIds');
  const maxInstruments = maxInstrumentsOf(required(instrumentIds.pattern, 'string', 'the pattern of instrumentIds'));
  const interval = schemaOf(parameters, 'interval');
  const limit = schemaOf(parameters, 'limit');
  const names = (interval.enum ?? []).map((name) => `'${name}'`).join(', ');
  const defaultInterval = required(interval.default, 'string', 'the default of interval');
  const defaultLimit = required(limit.default, 'number', 'the default of limit');
  const minLimit = required(limit.minimum, 'number', 'the minimum of limit');
  const maxLimit = required(limit.maximum, 'number', 'the maximum of limit');
  return [
    '// Generated from contracts/openapi/query-v1.json by scripts/generate-contracts.mjs; do not edit.',
    '// Run: npm run contracts',
    '',
    '/** The bar lengths that the bars of the Query API accept in the query parameter interval. */',
    `export const barIntervals = [${names}] as const;`,
    '',
    '/** One of the bar lengths of the Query API. */',
    'export type BarInterval = (typeof barIntervals)[number];',
    '',
    '/** The bar length when the request names none. */',
    `export const defaultBarInterval: BarInterval = '${defaultInterval}';`,
    '',
    '/** The number of bars when the request names none. */',
    `export const defaultBarLimit = ${String(defaultLimit)};`,
    '',
    '/** The fewest bars one request may ask for. */',
    `export const minBarLimit = ${String(minLimit)};`,
    '',
    '/** The most bars one request may ask for. */',
    `export const maxBarLimit = ${String(maxLimit)};`,
    '',
    '/** The most instruments one request for the bars of several instruments may name. */',
    `export const maxBarInstruments = ${String(maxInstruments)};`,
    '',
  ].join('\n');
}

const outputs = [];
for (const { schema, output } of contracts) {
  const generated = await compileFromFile(schema, {
    bannerComment: banner,
    cwd: path.dirname(schema),
    style: { singleQuote: true },
  });
  outputs.push({ output, generated });
}
outputs.push({ output: queryParameters, generated: await generateQueryParameters() });

let stale = 0;
for (const { output, generated } of outputs) {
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
