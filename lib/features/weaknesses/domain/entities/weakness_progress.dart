/// Progression tier for a tracked [Weakness] derived from linked habit check-ins.
enum WeaknessStage { unlinked, starting, improving, steady, mastered }

/// Aggregated 7-day and 30-day progress metrics for a single [Weakness].
class WeaknessProgress {
  const WeaknessProgress({
    required this.weaknessId,
    required this.linkedHabitsCount,
    required this.completedCheckIns30d,
    required this.rate30d,
    required this.rate7d,
    required this.totalMetricValue,
    required this.stage,
  });

  const WeaknessProgress.unlinked(this.weaknessId)
    : linkedHabitsCount = 0,
      completedCheckIns30d = 0,
      rate30d = 0.0,
      rate7d = 0.0,
      totalMetricValue = 0.0,
      stage = WeaknessStage.unlinked;

  final String weaknessId;
  final int linkedHabitsCount;
  final int completedCheckIns30d;
  final double rate30d;
  final double rate7d;
  final double totalMetricValue;
  final WeaknessStage stage;
}
