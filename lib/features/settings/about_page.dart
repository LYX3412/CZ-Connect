import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_version.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            pinned: true,
            title: const Text('关于滁职通'),
            backgroundColor: colors.surface,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
            sliver: SliverList.list(
              children: const [
                _BrandHero(),
                SizedBox(height: 28),
                _SectionTitle(
                  title: '开源项目与作者',
                  icon: Icons.favorite_outline_rounded,
                ),
                SizedBox(height: 12),
                _ProjectCard(
                  title: 'CZ-Connect',
                  author: 'LYX3412',
                  description: '滁职通（CZ-Connect）是面向滁州职业技术学院学生的开源校园助手。项目在这里持续更新安装包、版本说明与改进计划，也欢迎同学们反馈问题和参与建设。',
                  url: 'https://github.com/LYX3412/CZ-Connect',
                  action: '查看 CZ-Connect 项目主页',
                  accent: Color(0xFF1A9B78),
                  icon: Icons.hub_rounded,
                ),
                SizedBox(height: 12),
                _ProjectCard(
                  title: 'newclass',
                  author: 'adnogpu',
                  description:
                      '滁职通基于 adnogpu 的开源项目 newclass 发展而来，延续校园课表、校历、电费与生活服务体验。',
                  url: 'https://github.com/adnogpu/newclass',
                  action: '查看 adnogpu 的 newclass',
                  accent: Color(0xFF3178C6),
                  icon: Icons.menu_book_rounded,
                ),
                SizedBox(height: 12),
                _ProjectCard(
                  title: '拾光课程表',
                  author: 'XingHeYuZhuan',
                  project: 'shiguangschedule',
                  description:
                      '感谢拾光课程表开源作者及其项目。课表导入、周视图、提醒与个性化能力的设计，参考并受益于这个开源项目。',
                  url: 'https://github.com/ShiguangSchedule/shiguangschedule',
                  action: '查看拾光课程表项目',
                  accent: Color(0xFF7C5CBF),
                  icon: Icons.calendar_month_rounded,
                ),
                SizedBox(height: 28),
                _SectionTitle(
                  title: '关于这个应用',
                  icon: Icons.info_outline_rounded,
                ),
                SizedBox(height: 12),
                _AboutCard(),
                SizedBox(height: 24),
                _Footer(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandHero extends StatelessWidget {
  const _BrandHero();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primaryContainer, colors.secondaryContainer],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: colors.primary.withValues(alpha: 0.24),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(
              Icons.school_rounded,
              color: colors.onPrimary,
              size: 38,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            '滁职通',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: colors.onPrimaryContainer,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'CZConnect',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.onPrimaryContainer.withValues(alpha: 0.72),
              letterSpacing: 1.8,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '校园课表与生活助手',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: colors.onPrimaryContainer),
          ),
          const SizedBox(height: 6),
          Text(
            '把课表、校历、宿舍用电与校园入口放进一个轻盈的应用。',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              height: 1.55,
              color: colors.onPrimaryContainer.withValues(alpha: 0.82),
            ),
          ),
          const SizedBox(height: 20),
          FutureBuilder<String>(
            future: AppVersion.label(),
            builder: (context, snapshot) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: colors.surface.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                snapshot.data ?? '滁职通',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Icon(icon, size: 19, color: colors.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.title,
    required this.author,
    required this.description,
    required this.url,
    required this.action,
    required this.accent,
    required this.icon,
    this.project,
  });

  final String title;
  final String author;
  final String? project;
  final String description;
  final String url;
  final String action;
  final Color accent;
  final IconData icon;

  Future<void> _open(BuildContext context) async {
    try {
      final opened = await const MethodChannel('newclass/native')
          .invokeMethod<bool>('openExternalUrl', {'url': url});
      if (opened != true && context.mounted) {
        _showError(context);
      }
    } catch (_) {
      if (context.mounted) _showError(context);
    }
  }

  void _showError(BuildContext context) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('无法打开浏览器，请手动访问 $url')));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final muted = colors.onSurfaceVariant;
    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: accent, size: 25),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        project == null
                            ? '开源作者 · $author'
                            : '开源作者 · $author / $project',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              description,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(height: 1.6),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () => _open(context),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: Text(action),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            _AboutRow(
              icon: Icons.calendar_today_rounded,
              label: '课表与校历',
              value: '课程导入、周视图、校历与提醒',
            ),
            const SizedBox(height: 14),
            _AboutRow(
              icon: Icons.bolt_rounded,
              label: '校园生活',
              value: '宿舍电费、快递与常用校园入口',
            ),
            const SizedBox(height: 14),
            _AboutRow(
              icon: Icons.palette_outlined,
              label: '个性化',
              value: '主题、桌面组件与课表偏好',
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 21, color: colors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                value,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          Icons.favorite_rounded,
          size: 18,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 8),
        Text(
          '感谢每一位使用与反馈滁职通的同学',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
