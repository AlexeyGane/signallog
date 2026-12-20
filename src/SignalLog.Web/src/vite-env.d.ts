// The variables that the build defines for import.meta.env (vite.config.ts)
interface ImportMetaEnv {
  /** The commit that the site was built from, or dev for a build on a developer machine. */
  readonly VITE_BUILD_COMMIT: string;

  /** The base URL of the Query API on API Management, ending in /query/v1: the output queryUrl of the stack. */
  readonly VITE_QUERY_URL: string;

  /** The base URL of the live demo API on API Management, ending in /demo/v1: the output demoUrl of the stack. */
  readonly VITE_DEMO_URL: string;
}
