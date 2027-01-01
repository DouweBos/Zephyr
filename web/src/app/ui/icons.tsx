// Lucide stand-ins for the apps' SF Symbols, symbol by symbol (SF Symbols may not be used off Apple platforms).
import {
  Accessibility,
  ArrowBigUp,
  ArrowDownToLine,
  ArrowUpFromLine,
  BicepsFlexed,
  Bike,
  Cog,
  Crosshair,
  Dumbbell,
  Flame,
  Footprints,
  Gauge,
  Hand,
  Hexagon,
  Leaf,
  type LucideIcon,
  Luggage,
  Mountain,
  MoveLeft,
  MoveRight,
  PersonStanding,
  RotateCw,
  Route,
  Shield,
  ShieldHalf,
  Timer,
  Undo2,
  Waves,
  Weight,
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

/** A strength session's focus, after the apps' figure symbols. */
export const STRENGTH_FOCUS_ICONS: Record<string, LucideIcon> = {
  wholeBody: Dumbbell, // figure.strengthtraining.traditional
  lowerBody: Footprints, // figure.step.training
  upperBody: BicepsFlexed, // figure.cross.training
  posteriorChain: PersonStanding, // figure.rower
  power: Zap, // figure.jumprope
  core: Shield, // figure.core.training
  mobility: Accessibility, // figure.flexibility
};

/** An exercise's movement pattern. */
export const PATTERN_ICONS: Record<string, LucideIcon> = {
  squat: Dumbbell, // figure.strengthtraining.traditional
  hinge: Weight, // figure.strengthtraining.functional
  lunge: Footprints, // figure.step.training
  stepUp: ArrowBigUp, // figure.stairs
  horizontalPush: MoveRight, // figure.cross.training
  verticalPush: ArrowUpFromLine, // dumbbell
  horizontalPull: MoveLeft, // figure.rower
  verticalPull: ArrowDownToLine, // figure.climbing
  carry: Luggage, // suitcase
  antiExtension: Shield, // figure.core.training
  antiRotation: ShieldHalf, // figure.pilates
  antiLateralFlexion: ShieldHalf, // figure.barre
  rotation: RotateCw, // figure.golf
  hip: PersonStanding, // figure.cooldown
  calf: Footprints, // figure.walk
  upperBack: BicepsFlexed, // figure.arms.open
  grip: Hand, // hand.raised
  plyometric: Zap, // figure.jumprope
  mobility: Accessibility, // figure.flexibility
};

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
