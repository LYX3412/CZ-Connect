import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/storage/settings_store.dart';

/// Remembers a phone-number suffix for the two Meituan lockers on campus.
///
/// The platform does not expose a public locker lookup API, so this is a
/// deliberate local-only helper: it does not query or operate the locker.
class TakeoutLockerCard extends StatefulWidget {
  const TakeoutLockerCard({super.key});

  @override
  State<TakeoutLockerCard> createState() => _TakeoutLockerCardState();
}

class _TakeoutLockerCardState extends State<TakeoutLockerCard> {
  final _controller = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _controller.text = context.read<SettingsStore>().takeoutLockerTail;
    _loaded = true;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save(String site) async {
    final tail = _controller.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(tail)) {
      _notice('请输入手机号后四位');
      return;
    }
    setState(() => _saving = true);
    try {
      await context.read<SettingsStore>().updateTakeoutLocker(
        tail: tail,
        site: site,
      );
      if (mounted) _notice('已记住：$site · 尾号 $tail');
    } catch (_) {
      if (mounted) _notice('尾号保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clear() async {
    setState(() => _saving = true);
    try {
      await context.read<SettingsStore>().updateTakeoutLocker(
        tail: '',
        site: context.read<SettingsStore>().takeoutLockerSite,
      );
      if (!mounted) return;
      _controller.clear();
      _notice('已清除外卖柜尾号');
    } catch (_) {
      if (mounted) _notice('清除失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SettingsStore>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final site = store.takeoutLockerSite;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    size: 22,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('美团外卖柜', style: theme.textTheme.titleMedium),
                  ),
                  if (store.takeoutLockerTail.isNotEmpty)
                    Chip(
                      label: Text('尾号 ${store.takeoutLockerTail}'),
                      visualDensity: VisualDensity.compact,
                      side: BorderSide.none,
                      backgroundColor: colors.primaryContainer,
                      labelStyle: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '记住手机号后四位，取餐时快速查看。仅保存在本机，不会自动取件，也不会向美团发送请求。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: site,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '外卖柜位置',
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
                items: const [
                  DropdownMenuItem(value: '5号楼外卖柜', child: Text('5号楼外卖柜')),
                  DropdownMenuItem(value: '西门外卖柜', child: Text('西门外卖柜')),
                ],
                onChanged: _saving
                    ? null
                    : (value) async {
                        final store = context.read<SettingsStore>();
                        try {
                          await store.updateTakeoutLocker(
                            tail: store.takeoutLockerTail,
                            site: value ?? '5号楼外卖柜',
                          );
                        } catch (_) {
                          _notice('位置保存失败，请重试');
                        }
                      },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _controller,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '手机号后4位',
                  hintText: '例如 2588',
                  prefixIcon: Icon(Icons.dialpad_rounded),
                  counterText: '',
                ),
                onSubmitted: (_) => _save(site),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: _saving ? null : () => _save(site),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('保存尾号'),
                  ),
                  if (store.takeoutLockerTail.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _saving ? null : _clear,
                      child: const Text('清除'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
