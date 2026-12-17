import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loki/core/constants/app_routes.dart';
import 'package:loki/core/theme/app_theme.dart';
import 'package:loki/core/theme/app_widgets.dart';
import 'package:loki/core/utils/local_date_utils.dart';
import 'package:loki/features/habits/domain/entities/habit.dart';
import 'package:loki/features/habits/domain/repositories/habit_repository.dart';
import 'package:loki/features/habits/presentation/controllers/habits_controller.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness_progress.dart';
import 'package:loki/features/weaknesses/presentation/controllers/weaknesses_controller.dart';
import 'package:loki/features/weaknesses/presentation/widgets/weakness_stage_style.dart';

class WeaknessDetailPage extends StatefulWidget {
  const WeaknessDetailPage({super.key, this.initialWeakness});

  final Weakness? initialWeakness;

  @override
  State<WeaknessDetailPage> createState() => _WeaknessDetailPageState();
}

class _WeaknessDetailPageState extends State<WeaknessDetailPage> {
  WeaknessesController get _weaknessCtrl => Get.find<WeaknessesController>();
  HabitsController? get _habitsCtrl => Get.isRegistered<HabitsController>()
      ? Get.find<HabitsController>()
      : null;

  late final String _weaknessId;
  Weakness? _fallbackWeakness;

  @override
  void initState() {
    super.initState();
    final arg = widget.initialWeakness ?? Get.arguments;
    if (arg is Weakness) {
      _weaknessId = arg.id;
      _fallbackWeakness = arg;
    } else if (arg is String) {
      _weaknessId = arg;
    } else {
      _weaknessId = '';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _habitsCtrl?.loadAllHabits();
    });
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _weaknessCtrl.loadWeaknesses(),
      if (_habitsCtrl != null) _habitsCtrl!.loadAllHabits(),
    ]);
  }

  String _formatWeekdays(int mask) {
    if (mask == LocalDateUtils.allWeekdaysMask) return 'Hằng ngày';
    const labels = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    final active = <String>[];
    for (var i = 0; i < 7; i++) {
      if ((mask & (1 << i)) != 0) active.add(labels[i]);
    }
    return active.isEmpty ? 'Chưa đặt lịch' : active.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colors(context);

    return Obx(() {
      final weakness =
          _weaknessCtrl.weaknesses
              .where((w) => w.id == _weaknessId)
              .firstOrNull ??
          _fallbackWeakness;

      if (weakness == null) {
        return CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            middle: const Text('Chi tiết điểm yếu'),
            border: Border(bottom: BorderSide(color: c.border, width: 0.6)),
          ),
          child: const SafeArea(
            child: LokiEmptyState(
              icon: CupertinoIcons.scope,
              title: 'Không tìm thấy điểm yếu',
              subtitle: 'Điểm yếu này có thể đã được lưu trữ hoặc xoá.',
            ),
          ),
        );
      }

      final progress = _weaknessCtrl.progressByWeaknessId[weakness.id];
      final stage = progress?.stage ?? WeaknessStage.unlinked;
      final stageStyle = weaknessStageStyle(c, stage);

      final linkedHabits =
          (_habitsCtrl?.allHabits ?? const <HabitWithSchedule>[])
              .where(
                (item) =>
                    item.habit.status != HabitStatus.archived &&
                    item.habit.weaknessIds.contains(weakness.id),
              )
              .toList();

      return LokiLoadingOverlay(
        isLoading: _weaknessCtrl.isSaving.value,
        child: CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            middle: const Text('Chi tiết điểm yếu'),
            border: Border(bottom: BorderSide(color: c.border, width: 0.6)),
            trailing: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              minimumSize: const Size(44, 32),
              onPressed: () =>
                  Get.toNamed(AppRoutes.weaknessForm, arguments: weakness),
              child: Text(
                'Sửa',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.primary,
                ),
              ),
            ),
          ),
          child: SafeArea(
            child: LokiFabScrollView(
              fabLabel: 'Thêm thói quen',
              onFabPressed: () async {
                await Get.toNamed(AppRoutes.habitForm, arguments: weakness.id);
                await _refreshAll();
              },
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  CupertinoSliverRefreshControl(onRefresh: _refreshAll),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                    sliver: SliverList.list(
                      children: [
                        LokiCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: c.primarySoft,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      CupertinoIcons.bolt_fill,
                                      size: 20,
                                      color: c.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          weakness.title,
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700,
                                            color: c.textPrimary,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        LokiPillBadge(
                                          label: stageStyle.label,
                                          color: stageStyle.color,
                                          backgroundColor:
                                              stageStyle.background,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (weakness.actionOrientation
                                  .trim()
                                  .isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: c.surfaceMuted,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    weakness.actionOrientation,
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                              if (weakness.metricLabel != null) ...[
                                const SizedBox(height: 10),
                                LokiPillBadge(
                                  icon: CupertinoIcons.chart_bar_alt_fill,
                                  label:
                                      progress != null &&
                                          progress.totalMetricValue > 0
                                      ? '${weakness.metricLabel!} • ${progress.totalMetricValue.toStringAsFixed(0)}'
                                      : weakness.metricLabel!,
                                  color: c.primary,
                                  backgroundColor: c.primarySoft,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _ProgressBentoStrip(progress: progress),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Thói quen đang gắn',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: c.textSecondary,
                                ),
                              ),
                            ),
                            Text(
                              '${linkedHabits.length} thói quen',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: c.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if ((_habitsCtrl?.isLoadingAll.value ?? false) &&
                            linkedHabits.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 32),
                            child: Center(
                              child: CupertinoActivityIndicator(radius: 12),
                            ),
                          )
                        else if (linkedHabits.isEmpty)
                          const LokiEmptyState(
                            icon: CupertinoIcons.link,
                            title: 'Chưa gắn thói quen nào',
                            subtitle:
                                'Nhấn + để tạo thói quen hằng ngày gắn với điểm yếu này.',
                          )
                        else
                          ...linkedHabits.map(
                            (item) => LokiCard(
                              margin: const EdgeInsets.only(bottom: 10),
                              onTap: () async {
                                await Get.toNamed(
                                  AppRoutes.habitForm,
                                  arguments: item,
                                );
                                await _refreshAll();
                              },
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.habit.title,
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          item.habit.targetDurationMinutes !=
                                                  null
                                              ? '${_formatWeekdays(item.activeSchedule.weekdaysMask)} • ${item.habit.targetDurationMinutes}p'
                                              : _formatWeekdays(
                                                  item
                                                      .activeSchedule
                                                      .weekdaysMask,
                                                ),
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: c.textSecondary,
                                          ),
                                        ),
                                        if (item.habit.currentTarget !=
                                            null) ...[
                                          const SizedBox(height: 6),
                                          LokiPillBadge(
                                            label:
                                                'Đang làm: ${item.habit.currentTarget!}',
                                            color: c.primary,
                                            backgroundColor: c.primarySoft,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const CupertinoListTileChevron(),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _ProgressBentoStrip extends StatelessWidget {
  const _ProgressBentoStrip({required this.progress});

  final WeaknessProgress? progress;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colors(context);
    final rate30 = (progress?.rate30d ?? 0.0).clamp(0.0, 1.0);
    final rate7 = (progress?.rate7d ?? 0.0).clamp(0.0, 1.0);
    final checkIns = progress?.completedCheckIns30d ?? 0;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 6,
            child: LokiCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Tiến bộ 30 ngày',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${(rate30 * 100).round()}%',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: c.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$checkIns lượt',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: rate30,
                      minHeight: 6,
                      backgroundColor: c.surfaceMuted,
                      valueColor: AlwaysStoppedAnimation<Color>(c.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 4,
            child: LokiCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Tuần này',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${(rate7 * 100).round()}%',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: rate7,
                      minHeight: 6,
                      backgroundColor: c.surfaceMuted,
                      valueColor: AlwaysStoppedAnimation<Color>(c.accentAmber),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
