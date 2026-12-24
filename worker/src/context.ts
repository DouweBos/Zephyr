import type { Env } from "./env";

export type WaitUntil = (promise: Promise<unknown>) => void;

export interface Ctx {
  request: Request;
  env: Env;
  url: URL;
  now: number;
  waitUntil: WaitUntil;
  /** Clerk `sub`; empty on unauthenticated routes. */
  userId: string;
  params: string[];
}
