// The variables that the build defines for import.meta.env (vite.config.ts)
interface ImportMetaEnv {
  /** The commit that the site was built from, or dev for a build on a developer machine. */
  readonly VITE_BUILD_COMMIT: string;
}
