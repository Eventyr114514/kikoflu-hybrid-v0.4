import 'dart:async';

import 'package:flutter/material.dart';

/// 启动扫描出结果后的小提示：淡入 → 停 4.4 秒 → 淡出，总共约 5 秒。
///
/// 用 Overlay 而不是 SnackBar：SnackBar 的进出场是系统默认曲线、还会占底部
/// 操作区，这里要的是「轻轻飘一下就走」。
class ScanResultToast {
  ScanResultToast._();

  static void show(BuildContext context, int count, {VoidCallback? onTap}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ScanToastHost(
        count: count,
        onTap: onTap,
        onDisposed: () {
          if (entry.mounted) entry.remove();
        },
      ),
    );
    overlay.insert(entry);
  }
}

class _ScanToastHost extends StatefulWidget {
  const _ScanToastHost({
    required this.count,
    required this.onDisposed,
    this.onTap,
  });

  final int count;
  final VoidCallback onDisposed;
  final VoidCallback? onTap;

  @override
  State<_ScanToastHost> createState() => _ScanToastHostState();
}

class _ScanToastHostState extends State<_ScanToastHost>
    with SingleTickerProviderStateMixin {
  static const _fade = Duration(milliseconds: 300);
  static const _hold = Duration(milliseconds: 4400);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _fade,
  );
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _holdTimer = Timer(_hold, () async {
      if (!mounted) return;
      await _controller.reverse();
      widget.onDisposed();
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 避开底部悬浮按钮和播放条
    final bottom = MediaQuery.paddingOf(context).bottom + 96;
    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom,
      child: IgnorePointer(
        ignoring: widget.onTap == null,
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _controller, curve: Curves.easeOut),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.15),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(parent: _controller, curve: Curves.easeOut),
            ),
            child: Center(
              child: Material(
                color: theme.colorScheme.inverseSurface.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(999),
                elevation: 6,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: widget.onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.library_add_check,
                          size: 16,
                          color: theme.colorScheme.onInverseSurface,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '本次入库 ${widget.count} 个音声文件',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onInverseSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
