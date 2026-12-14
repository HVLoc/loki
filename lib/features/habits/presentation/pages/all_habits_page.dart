import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loki/core/constants/app_routes.dart';
import 'package:loki/core/theme/app_theme.dart';
import 'package:loki/core/theme/app_widgets.dart';
import 'package:loki/core/utils/local_date_utils.dart';
import 'package:loki/features/habits/domain/entities/habit.dart';
import 'package:loki/features/habits/domain/entities/habit_target_history.dart';
import 'package:loki/features/habits/domain/repositories/habit_repository.dart';
import 'package:loki/features/habits/presentation/controllers/habits_controller.dart';
import 'package:loki/features/habits/presentation/widgets/habit_action_sheets.dart';
import 'package:loki/features/weaknesses/presentation/controllers/weaknesses_controller.dart';

class AllHabitsPage extends StatefulWidget {
  const AllHabitsPage({super.key});

  @override
  State<AllHabitsPage> createState() => _AllHabitsPageState();
}

class _AllHabitsPageState extends State<AllHabitsPage> {
  bool _showArchived = false;

  HabitsController get _controller => Get.find<HabitsController>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.loadAllHabits();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colors(context);
    final weaknessesCtrl = Get.isRegistered<WeaknessesController>()
        ? Get.find<WeaknessesController>()
        : null;

    return Obx(
      () => LokiLoadingOverlay(
        isLoading: _controller.isSaving.value,
        child: CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            middle: const Text('Tất cả thói quen'),
            border: Border(bottom: BorderSide(color: c.border, width: 0.6)),
          ),
          child: SafeArea(
            child: LokiFabScrollView(
              fabLabel: 'add_habit'.tr,
              onFabPressed: () async {
                await Get.toNamed(AppRoutes.habitForm);
                await _controller.loadAllHabits();
              },
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  CupertinoSliverRefreshControl(
                    onRefresh: _controller.loadAllHabits,
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: CupertinoSlidingSegmentedControl<bool>(
                        backgroundColor: c.surfaceMuted,
                        thumbColor: c.surface,
                        groupValue: _showArchived,
                        children: {
                          false: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            child: Text(
                              'Đang hoạt động',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          true: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            child: Text(
                              'Đã lưu trữ',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        },
                        onValueChanged: (v) {
                          if (v != null) setState(() => _showArchived = v);
                        },
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Obx(() {
                      if (_controller.isLoadingAll.value &&
                          _controller.allHabits.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 80),
                          child: Center(
                            child: CupertinoActivityIndicator(radius: 14),
                          ),
                        );
                      }

                      final filtered = _controller.allHabits.where((item) {
                        final isArchived =
                            item.habit.status == HabitStatus.archived;
                        return _showArchived ? isArchived : !isArchived;
                      }).toList();

                      if (filtered.isEmpty) {
                        return LokiEmptyState(
                          icon: _showArchived
                              ? CupertinoIcons.archivebox
                              : CupertinoIcons.sparkles,
                          title: _showArchived
                              ? 'Chưa có thói quen lưu trữ'
                              : 'Chưa có thói quen nào',
                          subtitle: _showArchived
                              ? 'Các thói quen bạn tạm dừng hoặc lưu trữ sẽ hiển thị tại đây.'
                              : 'Nhấn + để tạo thói quen đầu tiên.',
                        );
                      }

                      final weaknessMap = <String, String>{
                        if (weaknessesCtrl != null)
                          for (final w in weaknessesCtrl.weaknesses)
                            w.id: w.title,
                      };

                      return ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (ctx, index) => _AllHabitCard(
                          item: filtered[index],
                          weaknessMap: weaknessMap,
                          controller: _controller,
                        ),
                      );
                    }),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AllHabitCard extends StatelessWidget {
  const _AllHabitCard({
    required this.item,
    required this.weaknessMap,
    required this.controller,
  });

  final HabitWithSchedule item;
  final Map<String, String> weaknessMap;
  final HabitsController controller;

  String _formatWeekdays(int mask) {
    if (mask == LocalDateUtils.allWeekdaysMask) return 'Hằng ngày';
    const labels = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    final active = <String>[];
    for (var i = 0; i < 7; i++) {
      if ((mask & (1 << i)) != 0) active.add(labels[i]);
    }
    return active.isEmpty ? 'Chưa đặt lịch' : active.join(', ');
  }

  String _formatReminder(int? mins) {
    if (mins == null) return '';
    final h = (mins ~/ 60).toString().padLeft(2, '0');
    final m = (mins % 60).toString().padLeft(2, '0');
    return ' • $h:$m';
  }

  Future<void> _openTargetHistory(BuildContext context) async {
    final c = AppTheme.colors(context);
    final history = await controller.fetchTargetHistory(item.habit.id);
    if (!context.mounted) return;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoPopupSurface(
        child: Material(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 360,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: Text(
                      'Mục tiêu đã qua • ${item.habit.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  Divider(height: 1, color: c.border),
                  Expanded(
                    child: history.isEmpty
                        ? Center(
                            child: Text(
                              'Chưa có mục tiêu nào hoàn thành hoặc thay đổi.',
                              style: TextStyle(
                                fontSize: 14,
                                color: c.textSecondary,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: history.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 16, color: c.border),
                            itemBuilder: (_, i) {
                              final h = history[i];
                              final completed =
                                  h.outcome == TargetOutcome.completed;
                              return Row(
                                children: [
                                  Icon(
                                    completed
                                        ? CupertinoIcons
                                              .check_mark_circled_solid
                                        : CupertinoIcons
                                              .arrow_2_circlepath_circle_fill,
                                    size: 20,
                                    color: completed
                                        ? c.primary
                                        : c.accentAmber,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          h.targetTitle,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          LocalDateUtils.format(h.endedAt),
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: c.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  LokiPillBadge(
                                    label: completed ? 'Đã xong' : 'Đã đổi',
                                    color: completed
                                        ? c.primary
                                        : c.accentAmber,
                                    backgroundColor: completed
                                        ? c.primarySoft
                                        : c.accentAmberSoft,
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.colors(context);
    final habit = item.habit;
    final isArchived = habit.status == HabitStatus.archived;
    final scheduleText =
        '${_formatWeekdays(item.activeSchedule.weekdaysMask)}'
        '${_formatReminder(item.activeSchedule.reminderTimeMinutes)}';
    final linkedNames = habit.weaknessIds
        .map((id) => weaknessMap[id])
        .whereType<String>()
        .toList();

    return LokiCard(
      onTap: () async {
        await Get.toNamed(AppRoutes.habitForm, arguments: item);
        await controller.loadAllHabits();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      habit.title,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      habit.targetDurationMinutes != null
                          ? '$scheduleText • ${habit.targetDurationMinutes}p'
                          : scheduleText,
                      style: TextStyle(fontSize: 13, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              LokiPillBadge(
                label: isArchived ? 'Lưu trữ' : 'Hoạt động',
                color: isArchived ? c.textSecondary : c.primary,
                backgroundColor: isArchived ? c.surfaceMuted : c.primarySoft,
              ),
            ],
          ),
          if (linkedNames.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: linkedNames
                  .map(
                    (name) => LokiPillBadge(
                      icon: CupertinoIcons.scope,
                      label: name,
                      color: c.accentAmber,
                      backgroundColor: c.accentAmberSoft,
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: habit.currentTarget != null
                        ? c.primarySoft
                        : c.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    habit.currentTarget != null
                        ? 'Đang làm: ${habit.currentTarget!}'
                        : 'Chưa đặt mục tiêu cụ thể',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: habit.currentTarget != null
                          ? c.primary
                          : c.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                minimumSize: const Size(44, 32),
                color: c.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                onPressed: () async {
                  final res = await showSwitchTargetSheet(
                    context,
                    habitTitle: habit.title,
                    currentTarget: habit.currentTarget,
                  );
                  if (res != null) {
                    await controller.switchTarget(
                      habitId: habit.id,
                      newTarget: res.newTarget,
                      markPreviousCompleted: res.markPreviousCompleted,
                    );
                  }
                },
                child: Text(
                  habit.currentTarget != null ? 'Đổi' : 'Đặt mục tiêu',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(44, 32),
                color: c.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                onPressed: () => _openTargetHistory(context),
                child: Text(
                  'Lịch sử mục tiêu',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(44, 32),
                color: isArchived ? c.primarySoft : c.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                onPressed: () => controller.toggleArchiveHabit(habit),
                child: Text(
                  isArchived ? 'Khôi phục' : 'Lưu trữ',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isArchived ? c.primary : c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
