// Lucide stand-ins for the apps' SF Symbols, symbol by symbol (SF Symbols may not be used off Apple platforms).
import {
  Bike,
  Cog,
  Crosshair,
  Dumbbell,
  Flame,
  Gauge,
  Hexagon,
  Leaf,
  type LucideIcon,
  Mountain,
  Route,
  Timer,
  Undo2,
  Waves,
  Wind,
  Zap,
} from "lucide-react";

export const CATEGORY_ICONS: Record<string, LucideIcon> = {
  recovery: Leaf, // leaf
  endurance: Route, // road.lanes
  tempo: Waves, // metronome
  sweetSpot: Crosshair, // scope
  threshold: Gauge, // gauge.with.dots.needle.67percent
  vo2max: Wind, // lungs
  anaerobic: Flame, // flame
  sprint: Zap, // bolt
  torque: Cog, // gearshape.2
  test: Timer, // stopwatch
};

export const FOCUS_ICONS: Record<string, LucideIcon> = {
  gettingStarted: Bike, // figure.outdoor.cycle
  comeback: Undo2, // arrow.uturn.up
  allRound: Hexagon, // circle.hexagongrid
  climbing: Mountain, // mountain.2
  sprint: Zap, // bolt
  endurance: Route, // road.lanes
};

export const StrengthIcon = Dumbbell;

/** The zone a category trains, for its colour: Zone 1 recovery up to Zone 7 sprints. */
export const CATEGORY_ZONES: Record<string, number> = {
  recovery: 1,
  endurance: 2,
  tempo: 3,
  sweetSpot: 4,
  threshold: 4,
  vo2max: 5,
  anaerobic: 6,
  sprint: 7,
  torque: 3,
  test: 5,
};

export const zoneColor = (zone: number) => `var(--zone-${Math.min(Math.max(zone, 1), 7)})`;
