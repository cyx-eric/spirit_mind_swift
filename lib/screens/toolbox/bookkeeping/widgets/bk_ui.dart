import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class BkCupertinoScaffold extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  final VoidCallback? onBack;

  const BkCupertinoScaffold({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: Text(title),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: onBack ?? () => Navigator.of(context).maybePop(),
          child: const Icon(CupertinoIcons.back, size: 22),
        ),
        trailing: trailing,
      ),
      child: SafeArea(child: child),
    );
  }
}

class BkInsetGroup extends StatelessWidget {
  final List<Widget> children;

  const BkInsetGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              Divider(height: 1, color: Colors.white.withOpacity(0.08)),
          ],
        ],
      ),
    );
  }
}

class BkTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const BkTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.bodyLarge;
    final subtitleStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.white.withOpacity(0.6));
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      alignment: Alignment.centerLeft,
      onPressed: onTap,
      child: Row(
        children: [
          if (leading != null) ...[
            SizedBox(width: 28, height: 28, child: Center(child: leading)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: titleStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: subtitleStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ] else ...[
            const SizedBox(width: 8),
            Icon(CupertinoIcons.chevron_forward, size: 18, color: Colors.white.withOpacity(0.35)),
          ],
        ],
      ),
    );
  }
}

String bkFormatMoney(double v) {
  final abs = v.abs().toStringAsFixed(2);
  if (v < 0) return '-$abs';
  return abs;
}

