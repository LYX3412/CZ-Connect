import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/app_ui.dart';
import 'campus_map.dart';

/// Entry point for the campus map tools: the offline map and two panoramas.
class CampusMapHubPage extends StatelessWidget {
  const CampusMapHubPage({super.key});

  static const vrUrl = 'https://qj.720pai.cn/tour/a82b04e0ef8c8734';
  static const nightUrl =
      'https://www.720yun.com/t/x75loj5zy8uadg67i3?pano_id=lg2drHuGgooZIFBJ';
  static const _channel = MethodChannel('newclass/native');

  Future<void> _openExternal(
    BuildContext context, {
    required String url,
    required String label,
  }) async {
    var opened = false;
    try {
      opened =
          await _channel.invokeMethod<bool>('openExternalUrl', {'url': url}) ==
          true;
    } on MissingPluginException {
      // No native bridge (for example on desktop or in a widget test).
    } on PlatformException {
      // Fall through to copying the link.
    }
    if (!context.mounted || opened) return;
    try {
      await Clipboard.setData(ClipboardData(text: url));
    } catch (_) {}
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('无法打开浏览器，$label链接已复制')));
  }

  void _openMap(BuildContext context) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => const CampusMapPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('校园地图')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text(
              '选择查看方式',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '平面图适合查找地点，全景与夜景可在线浏览。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            _MapOption(
              title: '校园地图',
              subtitle: '查看校园平面图与离线地点，支持双指缩放',
              icon: Icons.map_outlined,
              accent: colors.primary,
              onTap: () => _openMap(context),
            ),
            const SizedBox(height: 12),
            _MapOption(
              title: '校园VR全景',
              subtitle: '沉浸式浏览校园实景',
              icon: Icons.public_outlined,
              accent: colors.secondary,
              external: true,
              onTap: () => _openExternal(context, url: vrUrl, label: '校园VR全景'),
            ),
            const SizedBox(height: 12),
            _MapOption(
              title: '校园夜景',
              subtitle: '俯瞰校园夜色',
              icon: Icons.nights_stay_outlined,
              accent: colors.tertiary,
              external: true,
              onTap: () => _openExternal(context, url: nightUrl, label: '校园夜景'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapOption extends StatelessWidget {
  const _MapOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
    this.external = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
  final bool external;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
          child: Row(
            children: [
              IconBadge(
                icon: icon,
                color: accent,
                background: accent.withValues(alpha: .11),
                iconSize: 23,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                external
                    ? Icons.arrow_outward_rounded
                    : Icons.chevron_right_rounded,
                size: 20,
                color: colors.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
