import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../models/library_scan.dart';

/// 一个可复用的进度弹窗状态。
///
/// 扫描、刷新、快照同步都使用同一个控制器：开始前创建，过程中 update，
/// 结束后 finish 或 fail。弹窗在运行中不允许关闭，结束后显示结果和“关闭”。
class TaskProgressState {
  final String title;
  final String phase;
  final String message;
  final bool running;
  final bool done;
  final bool failed;
  final int total;
  final int processed;
  final int added;
  final int updated;
  final int skipped;
  final int failedCount;
  final String? current;
  final bool showStats;

  const TaskProgressState({
    required this.title,
    required this.phase,
    required this.message,
    required this.running,
    required this.done,
    required this.failed,
    required this.total,
    required this.processed,
    required this.added,
    required this.updated,
    required this.skipped,
    required this.failedCount,
    this.current,
    this.showStats = true,
  });

  double? get fraction {
    if (total <= 0) return null;
    return (processed / total).clamp(0.0, 1.0).toDouble();
  }
}

class TaskProgressController extends ValueNotifier<TaskProgressState> {
  TaskProgressController({required String title})
      : super(TaskProgressState(
          title: title,
          phase: '准备中',
          message: '正在准备…',
          running: true,
          done: false,
          failed: false,
          total: 0,
          processed: 0,
          added: 0,
          updated: 0,
          skipped: 0,
          failedCount: 0,
        ));

  void update({
    String? phase,
    String? message,
    int? total,
    int? processed,
    int? added,
    int? updated,
    int? skipped,
    int? failedCount,
    String? current,
    bool? showStats,
  }) {
    final old = value;
    value = TaskProgressState(
      title: old.title,
      phase: phase ?? old.phase,
      message: message ?? old.message,
      running: old.running,
      done: old.done,
      failed: old.failed,
      total: total ?? old.total,
      processed: processed ?? old.processed,
      added: added ?? old.added,
      updated: updated ?? old.updated,
      skipped: skipped ?? old.skipped,
      failedCount: failedCount ?? old.failedCount,
      current: current ?? old.current,
      showStats: showStats ?? old.showStats,
    );
  }

  void applyScan(LibraryScanProgress progress) {
    final currentText = progress.current.isEmpty
        ? null
        : progress.current.take(3).join('、');
    update(
      phase: progress.phaseLabel,
      message: progress.message ??
          (progress.error ??
              (progress.total > 0
                  ? '已处理 ${progress.processed}/${progress.total}'
                  : '正在扫描…')),
      total: progress.total,
      processed: progress.processed,
      added: progress.added,
      updated: progress.updated,
      skipped: progress.skipped,
      failedCount: progress.failed,
      current: currentText,
    );
  }

  void finish({String? message}) {
    final old = value;
    value = TaskProgressState(
      title: old.title,
      phase: old.failed ? '失败' : '完成',
      message: message ?? old.message,
      running: false,
      done: true,
      failed: old.failed,
      total: old.total,
      processed: old.total > 0 ? old.total : old.processed,
      added: old.added,
      updated: old.updated,
      skipped: old.skipped,
      failedCount: old.failedCount,
      current: null,
      showStats: old.showStats,
    );
  }

  void fail(String message) {
    final old = value;
    value = TaskProgressState(
      title: old.title,
      phase: '失败',
      message: message,
      running: false,
      done: true,
      failed: true,
      total: old.total,
      processed: old.processed,
      added: old.added,
      updated: old.updated,
      skipped: old.skipped,
      failedCount: old.failedCount,
      current: null,
      showStats: old.showStats,
    );
  }
}

class TaskProgressDialog extends StatelessWidget {
  final TaskProgressController controller;

  const TaskProgressDialog({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TaskProgressState>(
      valueListenable: controller,
      builder: (context, state, _) {
        final scheme = Theme.of(context).colorScheme;
        final canClose = state.done || state.failed;
        final fraction = state.fraction;
        final statusColor = state.failed ? scheme.error : scheme.primary;
        return PopScope(
          canPop: canClose,
          child: Dialog(
            backgroundColor: scheme.surface,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: state.running
                              ? Padding(
                                  padding: const EdgeInsets.all(11),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: statusColor,
                                  ),
                                )
                              : Icon(
                                  state.failed
                                      ? Icons.error_outline_rounded
                                      : Icons.check_circle_outline_rounded,
                                  color: statusColor,
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                state.title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                state.phase,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: statusColor,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        if (canClose)
                          IconButton(
                            tooltip: '关闭',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                            style: IconButton.styleFrom(
                              foregroundColor: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: LinearProgressIndicator(
                              value: fraction,
                              minHeight: 9,
                              backgroundColor:
                                  scheme.surfaceContainerHighest,
                              color: statusColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          fraction == null ? '…' : '${(fraction * 100).round()}%',
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Text(
                        state.message,
                        key: ValueKey(state.message),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: state.failed
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                      ),
                    ),
                    if (state.current != null && state.current!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest
                              .withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '当前：${state.current}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (state.showStats)
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          if (state.total > 0)
                            _Chip(label: '总数', value: '${state.total}'),
                          _Chip(label: '已处理', value: '${state.processed}'),
                          _Chip(label: '新增', value: '${state.added}'),
                          if (state.updated > 0)
                            _Chip(label: '更新', value: '${state.updated}'),
                          if (state.skipped > 0)
                            _Chip(label: '跳过', value: '${state.skipped}'),
                          if (state.failedCount > 0)
                            _Chip(
                              label: '失败',
                              value: '${state.failedCount}',
                              danger: true,
                            ),
                        ],
                      ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            state.running
                                ? '任务运行中，完成前不能关闭'
                                : (state.failed ? '任务失败，可关闭后重试' : '任务已完成'),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: scheme.onSurfaceVariant
                                      .withValues(alpha: 0.8),
                                ),
                          ),
                        ),
                        if (canClose)
                          FilledButton.tonal(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('关闭'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final String value;
  final bool danger;

  const _Chip({required this.label, required this.value, this.danger = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = danger ? scheme.error : scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        '$label $value',
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

/// 显示一个不可关闭的进度弹窗，返回控制器供调用方更新。
TaskProgressController showTaskProgress(
  BuildContext context, {
  required String title,
}) {
  final controller = TaskProgressController(title: title);
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => TaskProgressDialog(controller: controller),
  ));
  return controller;
}
