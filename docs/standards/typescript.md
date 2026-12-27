# TypeScript coding standard

| Field | Value |
|---|---|
| Status | Active |
| Owner | Solution Architect |
| Implements | [ADR 0022](../adr/0022-web-ui-framework.md) (the web UI in React with TypeScript; the TypeScript standard is its first follow-up), [ADR 0012](../adr/0012-message-contract-and-versioning.md) (the contract types come from the schema) |
| Related | [C# coding standard](coding.md) (the same form for the .NET code), [Change workflow](change-workflow.md), [Concepts and their sources](concepts-and-sources.md) |

This standard records how TypeScript is written in `src/SignalLog.Web` and, for every rule, **what enforces it**. The rules come from the configuration files of that folder (`tsconfig.*.json`, `eslint.config.js`, `prettier.config.js`) and from the code as it is. Like the C# coding standard, it changes through a normal pull request without a new ADR.

## 1. Who enforces what

A rule is enforced by one of four things. As in the C# standard, the difference matters: a rule that only the review enforces will be broken one day.

| Enforcer | What it is | What it catches |
|---|---|---|
| **Type check** | `npm run typecheck`: `tsc --build` over the two projects of [section 2](#2-configuration-by-where-the-code-runs)[^ts-project-references] | Every compiler error with the options of [section 3](#3-types), in the page, the tests, the tool configuration and the scripts |
| **Lint** | `npm run lint`: ESLint with the `strictTypeChecked` and `stylisticTypeChecked` configurations of typescript-eslint, which read the types of the code[^tseslint-shared-configs][^tseslint-typed-linting], the recommended rules of ESLint and of React hooks, and the project rules of [section 5](#5-lint-rules); `--max-warnings 0` makes a warning fail too[^eslint-cli] | Unsafe use of `any`, promises that nobody awaits, non-null assertions, default exports in `src`, the rules of hooks, and the other rules of those configurations |
| **Format** | `npm run format:check`: `prettier --check .`, which fails when a file would change[^prettier-cli] | Indentation, quotes, semicolons, trailing commas and line breaks in every file of the folder except the generated contract types |
| **Review** | The owner reading the pull request, file by file ([change workflow, section 5](change-workflow.md#5-review-gate-a-resolved-thread-per-file)) | Everything else |

All four run in the job `web` of `ci.yml` on every pull request and on every push to `main`, with `npm audit`, `npm run contracts:check`, the tests and the build. The ruleset of `main` requires the job `web`, so a pull request whose UI code breaks a rule cannot be merged. The solution check of the change workflow (`Invoke-SolutionCheck`) covers only the .NET solution, so before a commit that changes the UI, run the npm scripts of the README by hand. The *Enforced by* entries were checked on 2026-12-15 with TypeScript 6.0.3, ESLint 10.17.0, typescript-eslint 8.75.0 and Prettier 3.10.3: each rule was broken on purpose in a probe file; [Appendix A](#appendix-a-how-the-enforcement-was-checked) lists the probes.

## 2. Configuration by where the code runs

The code of the folder runs in two places, and each place has its own TypeScript project, so that a file sees only the globals and types of the place where it runs.

| File | Holds | Runs in | Types |
|---|---|---|---|
| `tsconfig.app.json` | `src/`: the page and its tests | The browser (and jsdom in the tests) | `DOM`, `vite/client` |
| `tsconfig.node.json` | `vite.config.ts`, `eslint.config.js`, `prettier.config.js`, `scripts/` | Node.js | `node` |
| `tsconfig.base.json` | The compiler options of [section 3](#3-types), which both projects extend | — | — |
| `tsconfig.json` | Only the references to the two projects, with an empty `files` array | — | — |

`tsconfig.json` is a solution file: it references the two projects and holds no files itself, so no file is checked twice; the referenced projects set `composite`, and `tsc --build` checks the projects that are out of date.[^ts-project-references] Both projects set `noEmit`, because Vite builds the page; `tsc` only checks. The record of the last check (`.tsbuildinfo`) goes to `node_modules/.tmp`, which Git ignores.

The JavaScript files of the Node project (`eslint.config.js`, `prettier.config.js`, the `.mjs` scripts) are checked too (`allowJs`, `checkJs`). Their types come from JSDoc comments where inference is not enough, as in `prettier.config.js`.

| Rule | Enforced by |
|---|---|
| A new file goes into the project of the place where it runs; a file that runs in Node is not under `src/` | Type check (a Node global in `src/` or a DOM global in a script is an error); the place of the file: review |
| A compiler option that both projects need goes into `tsconfig.base.json`, not into one project | Review |

## 3. Types

| Rule | Enforced by |
|---|---|
| `strict` is on, with `noUncheckedIndexedAccess` (an indexed read may be `undefined`) and `exactOptionalPropertyTypes` (an optional property is absent or has its type, never an explicit `undefined`) | Type check |
| A property that comes only from an index signature is read with brackets: `tick['extra']`, never `tick.extra`. The open contract types (`[k: string]: unknown`) would otherwise accept a misspelt field such as `tick.pirce` without an error. Brackets say that the field may not be there[^ts-no-property-access-from-index-signature]; the stylistic rule `dot-notation` allows them for such a property[^tseslint-dot-notation] | Type check (`noPropertyAccessFromIndexSignature`, error `TS4111`) |
| No `any`. A value of unknown shape is `unknown` and is narrowed before use | Lint (`no-explicit-any` and the `no-unsafe-*` rules) |
| No non-null assertion (`value!`). Narrow the value with a check, or give the value a name of its exact type, as `replayLastEvent` in `fixture.ts` does for the tests | Lint (`no-non-null-assertion`) |
| A type that is only used as a type is imported with `import type` | Type check (`verbatimModuleSyntax`, error `TS1484`) |
| An object type is an `interface`, not a `type` alias of an object literal | Lint (`consistent-type-definitions`) |
| A call that returns nothing (`void`) stands alone as a statement. An arrow function whose body is such a call has braces: `() => { setNow(new Date()); }`, not `() => setNow(new Date())`, so the arrow does not look as if it returned a value[^tseslint-no-confusing-void-expression] | Lint (`no-confusing-void-expression`; its option `ignoreArrowShorthand` would allow the short form, and the project keeps the default) |
| Props, arrays and fields that the code does not change are `readonly` | Review |
| The contract types come only from `src/contracts`, which `npm run contracts` generates from `contracts/schemas`; the generated file is never edited | `contracts:check` in the job `web` ([ADR 0022](../adr/0022-web-ui-framework.md)) |
| No unused local or parameter, no fallthrough in `switch`, `override` on an overriding member | Type check (`noUnusedLocals`, `noUnusedParameters`, `noFallthroughCasesInSwitch`, `noImplicitOverride`) |

## 4. Modules and names

| Rule | Enforced by |
|---|---|
| Code under `src/` exports by name only, never `export default`: an import then names what it takes, and a rename reaches every import. The tool configuration files (`vite.config.ts`, `eslint.config.js`, `prettier.config.js`) keep their default export, because the tools load it | Lint (`no-restricted-syntax` with selectors for a default export, `src/**` only)[^eslint-no-restricted-syntax] |
| A file with a React component is `.tsx` and is named after the component in PascalCase (`PriceTable.tsx`); other modules are `.ts` in camelCase (`prices.ts`); a test is next to its module, `*.test.ts` or `*.test.tsx` | Review |
| A function name starts with a verb (`toRows`, `formatAge`); a component name is a noun | Review |
| A number with a meaning is a named constant with its unit in the name (`ageRefreshMilliseconds`, `secondsPerHour`) | Review |

## 5. Lint rules

The two configurations of typescript-eslint and the recommended rules of ESLint and React hooks apply to every file of the folder. The rules of `strictTypeChecked` and their options may change outside major versions of typescript-eslint[^tseslint-shared-configs], so an update of typescript-eslint can bring new errors; they are fixed in the pull request of that update.

The project adds or changes these rules:

| Rule | Why |
|---|---|
| `no-restricted-syntax` for default exports, in `src/**` | Named exports only ([section 4](#4-modules-and-names)) |
| `restrict-template-expressions` with `allowNumber: true` and the other options `false` | A number reads well in a template literal (`` `${seconds} s` ``). The strict configuration forbids it[^tseslint-restrict-template-expressions]. The options of a rule replace the ones of the configuration, so the other options are repeated as `false`; without them, `undefined` and `boolean` in a template would pass |

A rule is not turned off in a file with an `eslint-disable` comment without a reason on the same line, and the review has to accept it. There is no such comment in the code today.

`formatPrice` writes the price as JavaScript writes the number it received. The price of the contract is a JSON number, which TypeScript types as `number`. The price chart shows as many decimals as the prices of its bars carry (`toPricePrecision` in `bars.ts`), so the contract needs no number of decimals per instrument.

## 6. Formatting

Prettier formats every file of the folder: TypeScript, JavaScript, JSON, CSS, HTML and Markdown. `.prettierignore` leaves out `dist`, the generated contract types and `package-lock.json`.

| Option | Value | Why |
|---|---|---|
| `printWidth` | 120 | The line length of the C# code; `.editorconfig` sets the same `max_line_length` for these files, which Prettier also reads[^prettier-options] |
| `singleQuote` | `true` | The style of the code before Prettier |
| `endOfLine` | `auto` | Git checks the files out with CRLF on Windows and stores them with LF; `auto` keeps the line endings of the file[^prettier-options], so the check passes in both places |

The other options are Prettier's defaults: two spaces, semicolons, trailing commas. None of the typescript-eslint configurations enables formatting rules[^tseslint-shared-configs], so ESLint and Prettier do not disagree.

`printWidth` is the length that Prettier aims for, not a hard limit[^prettier-options]: a long string or a comment can stay longer. As in the C# standard, a line is at most 120 characters, and the review enforces the rest.

## 7. Comments

| Rule | Enforced by |
|---|---|
| An exported function, type or component has a JSDoc comment (`/** ... */`) that says what it is for, with the ADR behind it where there is one | Review |
| A comment explains **why** or names a source, not what the next line does | Review |
| The external source of a fact is cited by its key from `docs/references/sources.toml` in square brackets, with its URL in the same comment, as in the C# code ([C# standard, section 14](coding.md#14-comments)) | `check_references.py` |
| A number that someone may want to change is a setting in `.env` with its meaning, its unit and a link to the page that explains it; the code checks it when the page starts, and tests use the exported value, not a copy of it ([C# standard, sections 8 and 15](coding.md#8-magic-numbers-and-strings)) | Review |
| An HTTP status code is written with `HTTP` before it | Review |

## 8. The TypeScript version

The project uses TypeScript 6.0. TypeScript 7.0, the native compiler, was released on 2026-07-08 without an API for tools; tools that need the API keep TypeScript 6.0 next to it[^ts-2026-07-08-typescript-7-0]. typescript-eslint needs that API: on 2026-12-15 it supports TypeScript up to, not including, 6.1, and its support for a new version usually starts with the release candidate[^tseslint-dependency-versions]. TypeScript 7.1 ships a new API for tools[^ts-2026-10-20-typescript-7-1-beta].

| Rule | Enforced by |
|---|---|
| The project moves to TypeScript 7 in a story of its own once TypeScript 7.1 is released and the supported range of typescript-eslint includes it. That story also weighs Oxlint as the linter: its type-aware engine tsgolint v7 runs on TypeScript 7.0.2 and covers 59 of the 61 type-aware rules of typescript-eslint[^oxc-2026-07-22-type-aware-linting-stable]; the story checks the two missing rules and the rules of this standard that are not from typescript-eslint (the default-export selector of `no-restricted-syntax`, the React hooks rules) | Review. npm only warns (`ERESOLVE overriding peer dependency`) when `typescript` 7 is installed outside the peer range of typescript-eslint, so `.github/dependabot.yml` ignores the major updates of `typescript` until that story removes the rule |

Visual Studio can turn on TypeScript 7 for its editor by itself[^ts-2026-07-08-typescript-7-0]; that does not change the version that `npm run typecheck` uses.

## Appendix A. How the enforcement was checked

On 2026-12-15, with TypeScript 6.0.3, ESLint 10.17.0, typescript-eslint 8.75.0 and Prettier 3.10.3, each probe below was saved as `src/probe.ts` in a copy of the repository, and `tsc --build`, `eslint` and `prettier --check` were run. *Clean* means the tool reported nothing.

| Probe | Type check | Lint |
|---|---|---|
| `(t: PriceTick) => t.pirce` | error `TS4111` | clean |
| `import { PriceTick } from ...` for a type only | error `TS1484` | clean |
| `const x: any = 1` | clean | error `no-explicit-any` |
| `a[0]!` | clean | error `no-non-null-assertion` |
| A call of an async function without `await` | clean | error `no-floating-promises` |
| `export default f` in `src` | clean | error `no-restricted-syntax` |
| `` `${x} s` `` with a `number` | clean | clean |
| `` `${x}` `` with `string \| undefined`, with a `boolean`, with an `object` | clean | error `restrict-template-expressions` (and `no-base-to-string` for the object) |
| `let y = x` never changed | clean | error `prefer-const` |
| `type B = { c: string }` | clean | error `consistent-type-definitions` |
| `o['known']` on a `Record<string, string>` | clean | clean |
| `"double"` quotes, or a statement on one line that Prettier breaks | clean | clean; `prettier --check` fails |

The same checks with every file converted to CRLF line endings, as Git checks them out on Windows: Prettier and ESLint passed.

The first run of the strict configurations on the code of AB#71 found 12 errors: 2 `no-confusing-void-expression` in `App.tsx`, 5 `no-non-null-assertion` in the tests and 5 `restrict-template-expressions` for numbers in `prices.ts`. The code was changed for the first two, and the project option of [section 5](#5-lint-rules) covers the third.

[^ts-project-references]: [TypeScript Handbook, Project References](../references/index.md#ts-project-references), sections *What is a Project Reference?* and *Build Mode for TypeScript*.
[^tseslint-shared-configs]: [typescript-eslint, Shared Configs](../references/index.md#tseslint-shared-configs), sections `strict-type-checked`, `stylistic-type-checked` and *Formatting*.
[^tseslint-typed-linting]: [typescript-eslint, Linting with Type Information](../references/index.md#tseslint-typed-linting), `parserOptions.projectService`.
[^eslint-cli]: [ESLint, Command Line Interface Reference](../references/index.md#eslint-cli), option `--max-warnings`.
[^prettier-cli]: [Prettier, CLI](../references/index.md#prettier-cli), option `--check`.
[^ts-no-property-access-from-index-signature]: [TSConfig Reference, noPropertyAccessFromIndexSignature](../references/index.md#ts-no-property-access-from-index-signature).
[^tseslint-dot-notation]: [typescript-eslint, dot-notation](../references/index.md#tseslint-dot-notation), option `allowIndexSignaturePropertyAccess`.
[^eslint-no-restricted-syntax]: [ESLint, no-restricted-syntax](../references/index.md#eslint-no-restricted-syntax), the object form with `selector` and `message`.
[^tseslint-restrict-template-expressions]: [typescript-eslint, restrict-template-expressions](../references/index.md#tseslint-restrict-template-expressions), options and the defaults of the strict configuration.
[^prettier-options]: [Prettier, Options](../references/index.md#prettier-options), sections *Print Width* and *End of Line*.
[^ts-2026-07-08-typescript-7-0]: [Announcing TypeScript 7.0](../references/index.md#ts-2026-07-08-typescript-7-0).
[^tseslint-dependency-versions]: [typescript-eslint, Dependency Versions](../references/index.md#tseslint-dependency-versions), section *TypeScript*.
[^tseslint-no-confusing-void-expression]: [typescript-eslint, no-confusing-void-expression](../references/index.md#tseslint-no-confusing-void-expression), option `ignoreArrowShorthand`.
[^oxc-2026-07-22-type-aware-linting-stable]: [Oxc, Type-Aware Linting Stable](../references/index.md#oxc-2026-07-22-type-aware-linting-stable).
[^ts-2026-10-20-typescript-7-1-beta]: [Announcing TypeScript 7.1 Beta](../references/index.md#ts-2026-10-20-typescript-7-1-beta), section *TypeScript 7.1 API*.
