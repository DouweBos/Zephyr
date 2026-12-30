export interface RideFile {
  path: string;
  source?: string;
  text?: string;
}
export function engineBuilt(): boolean;
export function rideFiles(): Promise<RideFile[]>;
export function bundle(outDir: string): Promise<{ version: string; files: number; bytes: number } | null>;
