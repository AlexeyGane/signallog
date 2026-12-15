// ESLint for the web UI (docs/standards/typescript.md): the strict and stylistic rules of typescript-eslint with type
// information, and the rules of React hooks.
import js from '@eslint/js';
import { defineConfig, globalIgnores } from 'eslint/config';
import reactHooks from 'eslint-plugin-react-hooks';
import globals from 'globals';
import tseslint from 'typescript-eslint';

export default defineConfig(
  // src/contracts is generated; bin and obj can be left in a working copy by the Blazor project this one replaced
  globalIgnores(['dist', 'src/contracts', 'bin', 'obj']),
  {
    files: ['**/*.{ts,tsx,js,mjs}'],
    extends: [
      js.configs.recommended,
      tseslint.configs.strictTypeChecked,
      tseslint.configs.stylisticTypeChecked,
      reactHooks.configs.flat.recommended,
    ],
    languageOptions: {
      // The project service finds the tsconfig of each file: tsconfig.app.json or tsconfig.node.json
      parserOptions: { projectService: true, tsconfigRootDir: import.meta.dirname },
    },
    rules: {
      // A number reads well in a template literal (`${seconds} s`). The options replace the ones of the strict
      // configuration, so the rest are repeated as false: any, boolean, never, null, undefined and RegExp stay errors
      '@typescript-eslint/restrict-template-expressions': [
        'error',
        {
          allowNumber: true,
          allowAny: false,
          allowBoolean: false,
          allowNever: false,
          allowNullish: false,
          allowRegExp: false,
        },
      ],
    },
  },
  // The page runs in the browser; Node globals such as process are not there.
  {
    files: ['src/**/*.{ts,tsx}'],
    languageOptions: { globals: globals.browser },
    rules: {
      // Named exports only: an import names what it takes, and a rename reaches every import
      'no-restricted-syntax': [
        'error',
        { selector: 'ExportDefaultDeclaration', message: 'Use a named export.' },
        { selector: 'ExportSpecifier[exported.name="default"]', message: 'Use a named export.' },
      ],
    },
  },
  // Scripts and tool configuration run in Node.
  {
    files: ['scripts/**/*.mjs', '*.config.{js,ts}'],
    languageOptions: { globals: globals.node },
  },
);
