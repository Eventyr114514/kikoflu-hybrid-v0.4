import 'package:flutter/material.dart';

/// 蓝字 + 下划线，点击可去修改/跳转。
///
/// 设置页里凡是「用户可能想改的值」（地址、目录、仓库链接）都用它，
/// 让链接一眼看出来是能点的，而不是普通说明文字。
class InlineLink extends StatelessWidget {
  const InlineLink({
    super.key,
    required this.text,
    this.onTap,
    this.icon,
    this.fontSize = 12.5,
    this.maxLines,
  });

  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final double fontSize;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = onTap == null
        ? scheme.onSurfaceVariant
        : (scheme.primary.computeLuminance() > 0.5
            ? scheme.primary
            : const Color(0xFF1565C0));
    final child = Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        height: 1.5,
        color: color,
        fontWeight: FontWeight.w500,
        decoration: onTap == null ? null : TextDecoration.underline,
        decorationColor: color,
        decorationThickness: 1.2,
      ),
    );
    final row = icon == null
        ? child
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: fontSize + 4, color: color),
              const SizedBox(width: 6),
              Flexible(child: child),
            ],
          );
    if (onTap == null) {
      return Semantics(label: text, child: row);
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: row,
      ),
    );
  }
}
