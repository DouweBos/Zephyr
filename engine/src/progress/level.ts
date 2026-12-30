// Where a total of XP puts the rider (Level.swift, spec/engine/progression.md).

export interface Level {
  number: number;
  xp: number;
  /** XP where this level began and where the next begins (absent at the top). */
  startXP: number;
  nextXP?: number;
}

export const LEVEL_FIRST_STEP = 1000;
export const LEVEL_STEP_GROWTH = 500;
export const LEVEL_MAXIMUM = 50;

/** Total XP that reaches `level`. */
export function levelThreshold(level: number): number {
  const n = Math.max(0, level - 1);
  return LEVEL_FIRST_STEP * n + (LEVEL_STEP_GROWTH * n * (n - 1)) / 2;
}

export function levelFor(totalXP: number): Level {
  const xp = Math.max(0, totalXP);
  let number = 1;
  while (number < LEVEL_MAXIMUM && levelThreshold(number + 1) <= xp) number += 1;
  const level: Level = { number, xp, startXP: levelThreshold(number) };
  if (number < LEVEL_MAXIMUM) level.nextXP = levelThreshold(number + 1);
  return level;
}

/** Share of the way to the next level, 0–1; 1 at the top. */
export function levelProgress(level: Level): number {
  if (level.nextXP === undefined || !(level.nextXP > level.startXP)) return 1;
  return (level.xp - level.startXP) / (level.nextXP - level.startXP);
}

export const xpToNext = (level: Level): number | undefined =>
  level.nextXP === undefined ? undefined : level.nextXP - level.xp;
