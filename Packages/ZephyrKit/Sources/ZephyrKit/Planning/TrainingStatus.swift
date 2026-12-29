import Foundation

/// How trained the rider is, for the rules that treat newer and recreational riders differently: wider spacing between
/// hard days and a cap on the biggest VO2max nudge.
public enum TrainingStatus: String, Sendable {
  case lessTrained, trained

  /// Fitness (chronic load, TSS a day) from which a rider counts as trained.
  public static let trainedFitness = 50.0

  /// The on-ramps are less trained whatever their load; otherwise fitness decides.
  public static func of(fitness: Double, focus: TrainingFocus) -> TrainingStatus {
    focus.isOnRamp || fitness < trainedFitness ? .lessTrained : .trained
  }
}
