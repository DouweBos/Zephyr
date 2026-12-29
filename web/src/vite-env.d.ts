/// <reference types="vite/client" />

/** The apps' marketing version, from the Xcode project at build time. */
declare const __ZEPHYR_VERSION__: string;

interface ImportMetaEnv {
  readonly VITE_POSTHOG_KEY?: string;
  readonly VITE_POSTHOG_HOST?: string;
}
