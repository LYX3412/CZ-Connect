import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/accounts/campus_accounts.dart';
import '../../core/ui/app_ui.dart';
import 'campus_login_webview.dart';
import 'campus_map_hub.dart';

/// 校园页。学校统一门户的学生流程暂不稳定，入口统一改为维护提示；
/// 校园报修和地图继续使用各自的正式入口。
class CampusHomePage extends StatelessWidget {
  const CampusHomePage({super.key});

  static const _weComChannel = MethodChannel('newclass/native');
  static const maintenance = '维护中，请使用企业微信端';

  Future<void> _openWeCom(BuildContext context) async {
    var opened = false;
    try {
      opened = await _weComChannel.invokeMethod<bool>('openWeCom') == true;
    } on PlatformException {
      opened = false;
    } on MissingPluginException {
      opened = false;
    }
    if (!context.mounted || opened) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('未能打开企业微信，请确认已安装企业微信并重试')));
  }

  void _notice(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('$maintenance（可从本页下方打开企业微信）')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const actions = [
      (
        title: '校园报修',
        subtitle: '在线提交与查看进度',
        icon: Icons.handyman_outlined,
        portal: CampusPortal.repair,
      ),
    ];
    const applications = [
      (title: '我的申请', icon: Icons.assignment_outlined),
      (title: '我的待办', icon: Icons.fact_check_outlined),
      (title: '学生请假', icon: Icons.event_busy_outlined),
      (title: '6S宿舍申请', icon: Icons.bedroom_parent_outlined),
    ];

    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            const PageHeader(title: '校园'),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              color: colors.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconBadge(
                          icon: Icons.construction_rounded,
                          color: colors.error,
                          background: colors.error.withValues(alpha: .11),
                          iconSize: 26,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '校园服务',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                maintenance,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '校园门户、我的申请、我的待办、学生请假和6S宿舍申请等线上流程暂时关闭。请前往企业微信端办理。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      key: const ValueKey('open-wecom'),
                      onPressed: () => _openWeCom(context),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: const Text('打开企业微信'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text('常用功能', style: theme.textTheme.titleSmall),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) => GridView.count(
                crossAxisCount: constraints.maxWidth >= 560 ? 3 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: constraints.maxWidth >= 560 ? 1.55 : 1.28,
                children: [
                  for (final action in actions)
                    _CampusActionCard(
                      title: action.title,
                      subtitle: action.subtitle,
                      icon: action.icon,
                      onTap: () =>
                          openCampusLogin(context, portal: action.portal),
                    ),
                  _CampusActionCard(
                    title: '校园地图',
                    subtitle: '平面地图 · VR全景 · 夜景',
                    icon: Icons.map_outlined,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const CampusMapHubPage(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text('流程与学生服务', style: theme.textTheme.titleSmall),
            const SizedBox(height: 10),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (index, item) in applications.indexed) ...[
                    if (index > 0) const Divider(height: 1, indent: 68),
                    ListTile(
                      leading: Icon(item.icon, color: colors.outline),
                      title: Text(item.title),
                      subtitle: const Text(maintenance),
                      trailing: Icon(
                        Icons.lock_clock_outlined,
                        color: colors.outline,
                      ),
                      onTap: () => _notice(context),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _openWeCom(context),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('前往企业微信办理'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CampusActionCard extends StatelessWidget {
  const _CampusActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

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
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: colors.primary, size: 26),
              const Spacer(),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
