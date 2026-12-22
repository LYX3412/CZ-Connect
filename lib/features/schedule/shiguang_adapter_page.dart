import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/schedule/schedule_exchange.dart';
import '../../core/storage/settings_store.dart';

/// Runs a timetable adapter from the Shiguang community warehouse inside a
/// browser on the official academic system. All network requests and login
/// happen in that browser; only the adapter's parsed course JSON is returned.
class ShiguangAdapterPage extends StatefulWidget {
  const ShiguangAdapterPage({super.key, this.initialUrl});

  final String? initialUrl;

  @override
  State<ShiguangAdapterPage> createState() => _ShiguangAdapterPageState();
}

class _ShiguangAdapterPageState extends State<ShiguangAdapterPage> {
  late final String _channelName =
      'czconnect/shiguang_adapter_${DateTime.now().microsecondsSinceEpoch}';
  late final MethodChannel _channel = MethodChannel(_channelName);
  late final TextEditingController _url = TextEditingController(
    text: widget.initialUrl ?? 'https://jwxt.chzc.edu.cn/',
  );
  late String _pageUrl = _url.text.trim();
  var _webKey = UniqueKey();
  String? _script;
  String _status = '请先从教务适配仓库选择脚本并登录教务系统，再开始导入课表。';
  bool _running = false;
  bool _committed = false;
  bool _pageLoading = true;
  List<dynamic> _courses = const [];
  List<dynamic> _slots = const [];
  Map<String, dynamic> _config = const {};
  List<Map<String, dynamic>> _catalog = const [];
  String _catalogSource = '';

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_onNativeEvent);
    _loadBundledQingguo();
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    try {
      final raw = await rootBundle.loadString('assets/adapters/catalog.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final entries = (decoded['adapters'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      // 优先展示本校/通用的青果教务适配，避免用户在海量脚本中翻找。
      int rank(Map<String, dynamic> item) {
        final text = '${item['school']} ${item['id']} ${item['name']}';
        if (text.contains('CHZC') || text.contains('滁州')) return 0;
        if ('${item['school']}' == 'qingguo_jiaowu') return 1;
        if (text.contains('青果') || text.contains('安徽')) return 2;
        return 3;
      }
      entries.sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0
            ? byRank
            : '${a['name']}'.compareTo('${b['name']}');
      });
      if (!mounted) return;
      setState(() {
        _catalog = entries;
        _catalogSource = '${decoded['source'] ?? '拾光课程表教务适配仓库'}';
      });
    } catch (_) {
      // 内置青果脚本始终可用；目录加载失败不影响手动打开教务系统。
    }
  }

  String _categoryLabel(String category) => switch (category) {
    'BACHELOR_AND_ASSOCIATE' => '本专科',
    'POSTGRADUATE' => '研究生',
    'GENERAL_TOOL' => '通用工具',
    _ => '教务系统',
  };

  Future<void> _chooseAdapter() async {
    if (_catalog.isEmpty) {
      _notice('教务适配列表未载入，已保留内置青果教务脚本', error: true);
      return;
    }
    final search = TextEditingController();
    var query = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final normalized = query.trim().toLowerCase();
          final shown = normalized.isEmpty
              ? _catalog
              : _catalog.where((item) {
                  final haystack =
                      '${item['name']} ${item['school']} ${item['id']} ${item['description']} ${item['category']}'
                          .toLowerCase();
                  return haystack.contains(normalized);
                }).toList();
          return SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .88,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '教务适配仓库 · ${_catalog.length} 个脚本',
                          style: Theme.of(sheetContext).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    key: const ValueKey('adapter-search'),
                    controller: search,
                    onChanged: (value) => setSheetState(() => query = value),
                    decoration: const InputDecoration(
                      hintText: '搜索学校、脚本名称或适配器编号',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '来源：$_catalogSource（已内置，可离线选择）',
                      style: Theme.of(sheetContext).textTheme.bodySmall,
                    ),
                  ),
                ),
                Expanded(
                  child: shown.isEmpty
                      ? const Center(child: Text('未找到匹配的教务适配'))
                      : ListView.builder(
                          itemCount: shown.length,
                          itemBuilder: (context, index) {
                            final item = shown[index];
                            final selected = item['id'] == _scriptId;
                            return ListTile(
                              key: ValueKey('adapter-${item['id']}'),
                              selected: selected,
                              leading: const Icon(Icons.account_balance_rounded),
                              title: Text('${item['name']}'),
                              subtitle: Text(
                                '${_categoryLabel('${item['category']}')} · ${item['school']}'
                                '${'${item['url']}'.trim().isEmpty ? ' · 使用当前教务网址' : ''}',
                              ),
                              trailing: selected
                                  ? const Icon(Icons.check_circle_rounded)
                                  : null,
                              onTap: () {
                                Navigator.pop(sheetContext);
                                _selectAdapter(item);
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
    search.dispose();
  }

  String? _scriptId;

  Future<void> _selectAdapter(Map<String, dynamic> item) async {
    try {
      final source = await rootBundle.loadString('${item['asset']}');
      if (!mounted || source.trim().isEmpty) {
        _notice('该适配脚本为空，无法使用', error: true);
        return;
      }
      final importedUrl = '${item['url'] ?? ''}'.trim();
      setState(() {
        _script = source;
        _scriptId = '${item['id']}';
        if (importedUrl.startsWith('http://') ||
            importedUrl.startsWith('https://')) {
          _url.text = importedUrl;
          _pageUrl = importedUrl;
          _webKey = UniqueKey();
          _pageLoading = true;
        }
        _status =
            '已加载“${item['name']}”。${importedUrl.isEmpty ? '请确认当前教务网址' : '已切换该仓库配置的教务入口'}，登录后点击“开始导入”。';
      });
    } catch (_) {
      _notice('无法载入所选适配脚本，请重试', error: true);
    }
  }

  Future<void> _loadBundledQingguo() async {
    try {
      final source = await rootBundle.loadString(
        'assets/adapters/qingguo_01.js',
      );
      if (!mounted || _script != null || source.trim().isEmpty) return;
      setState(() {
        _script = source;
        _scriptId = 'qingguo_01';
        _status = '已内置拾光仓库的“青果教务通用适配”。请登录教务系统并切换到个人课表页面，再点击“开始导入”。';
      });
    } catch (_) {
      // A missing optional asset leaves the local-script picker available.
    }
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _url.dispose();
    super.dispose();
  }

  void _notice(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = text;
      if (error) _running = false;
    });
  }

  Future<void> _deliver(Object? id, Object? value) async {
    if (!mounted || id == null) return;
    await _channel.invokeMethod<void>('deliver', {
      'id': '$id',
      'valueJson': jsonEncode(value),
    });
  }

  Future<void> _openUrl() async {
    var value = _url.text.trim();
    if (value.isEmpty) return;
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      _notice('请输入有效的教务系统网址', error: true);
      return;
    }
    setState(() {
      _url.text = value;
      _pageUrl = value;
      _webKey = UniqueKey();
      _pageLoading = true;
      _running = false;
      _status = '正在打开教务系统…';
    });
  }

  Future<void> _pickScript() async {
    try {
      final picked = await const MethodChannel('newclass/native')
          .invokeMapMethod<String, dynamic>('pickScheduleImport');
      if (picked == null || !mounted) return;
      final name = '${picked['name'] ?? 'adapter.js'}';
      if (!name.toLowerCase().endsWith('.js')) {
        _notice('请选择拾光适配仓库中的 .js 脚本', error: true);
        return;
      }
      final source = '${picked['text'] ?? ''}';
      if (source.trim().isEmpty) {
        _notice('脚本内容为空', error: true);
        return;
      }
      setState(() {
        _script = source;
        _status = '已加载 $name，登录后点击“开始导入”。';
      });
    } catch (_) {
      _notice('无法读取脚本文件，请重试', error: true);
    }
  }

  Future<void> _run() async {
    final script = _script;
    if (_running) return;
    if (_pageLoading) {
      _notice('教务页面仍在加载，请稍后再试', error: true);
      return;
    }
    if (script == null || script.trim().isEmpty) {
      _notice('请先选择适配脚本 .js', error: true);
      return;
    }
    setState(() {
      _running = true;
      _committed = false;
      _courses = const [];
      _slots = const [];
      _config = const {};
      _status = '适配脚本正在读取教务课表…';
    });
    try {
      await _channel.invokeMethod<void>('runAdapter', {'script': script});
    } catch (_) {
      _notice('适配脚本启动失败，请重新打开教务页面后重试', error: true);
    }
  }

  Future<void> _onNativeEvent(MethodCall call) async {
    if (call.method != 'event' || !mounted) return;
    final raw = call.arguments;
    if (raw is! String) return;
    Map<String, dynamic> event;
    try {
      event = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    final payload = event['payload'] is Map
        ? Map<String, dynamic>.from(event['payload'] as Map)
        : <String, dynamic>{};
    final id = event['id'];
    switch ('${event['kind']}') {
      case 'pageStarted':
        if (mounted) setState(() => _pageLoading = true);
      case 'pageFinished':
        if (mounted) {
          setState(() {
            _pageLoading = false;
            if (!_running && _status.startsWith('正在打开')) {
              _status = '页面已打开。请登录教务系统并进入个人课表页面，再点击“开始识别”。';
            }
          });
        }
      case 'toast':
        _notice('${payload['message'] ?? ''}');
      case 'adapterError':
        _notice('适配脚本出错：${payload['message'] ?? '未知错误'}', error: true);
      case 'complete':
        if (!_committed && _courses.isNotEmpty) {
          // Some adapters only call saveImportedCourses and then notify
          // completion (the generic Qingguo HTML adapter does this).
          await _commit(const {'configJsonString': '{}'}, null);
        }
        if (mounted) setState(() => _running = false);
      case 'showAlert':
        final title = '${payload['titleText'] ?? '教务课表导入'}';
        final tip = '${payload['tipText'] ?? ''}';
        final button = '${payload['defaultText'] ?? '好的'}';
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(tip),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(button.isEmpty ? '好的' : button),
              ),
            ],
          ),
        );
        await _deliver(id, true);
      case 'showSingleSelection':
        await _selectSemester(payload, id);
      case 'showPrompt':
        await _promptDate(payload, id);
      case 'saveImportedCourses':
        try {
          final decoded = jsonDecode('${payload['coursesJsonString'] ?? ''}');
          _courses = decoded is List ? decoded : const [];
          await _deliver(id, _courses.isNotEmpty);
        } catch (_) {
          await _deliver(id, false);
        }
      case 'savePresetTimeSlots':
        try {
          final decoded = jsonDecode('${payload['timeSlotsJsonString'] ?? ''}');
          _slots = decoded is List ? decoded : const [];
          await _deliver(id, true);
        } catch (_) {
          await _deliver(id, false);
        }
      case 'saveComboSchedule':
        // The current CZConnect timetable uses one active bell schedule.
        // A combo can be acknowledged without pretending it was persisted.
        await _deliver(id, true);
      case 'saveCourseConfig':
        await _commit(payload, id);
    }
  }

  Future<void> _selectSemester(Map<String, dynamic> payload, Object? id) async {
    final rawItems = '${payload['itemsJsonString'] ?? '[]'}';
    List<String> items;
    try {
      final decoded = jsonDecode(rawItems);
      items = decoded is List ? decoded.map((e) => '$e').toList() : [rawItems];
    } catch (_) {
      items = [rawItems];
    }
    if (items.isEmpty || !mounted) {
      await _deliver(id, null);
      return;
    }
    final selected = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('${payload['titleText'] ?? '选择学期'}'),
        children: [
          for (var i = 0; i < items.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(items[i]),
              ),
            ),
        ],
      ),
    );
    await _deliver(id, selected);
  }

  Future<void> _promptDate(Map<String, dynamic> payload, Object? id) async {
    final controller = TextEditingController(
      text: '${payload['defaultText'] ?? ''}',
    );
    String? error;
    final value = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('${payload['titleText'] ?? '设置开学日期'}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ('${payload['tipText'] ?? ''}'.isNotEmpty) ...[
                Text('${payload['tipText']}'),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'YYYY-MM-DD',
                  errorText: error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final text = controller.text.trim();
                final date = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)
                    ? DateTime.tryParse(text)
                    : null;
                if (date == null ||
                    date.month < 1 ||
                    date.month > 12 ||
                    date.day < 1 ||
                    date.day > 31 ||
                    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}' !=
                        text) {
                  setDialogState(() => error = '请输入有效日期（例如 2026-09-01）');
                  return;
                }
                Navigator.pop(context, text);
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    await _deliver(id, value);
  }

  Future<void> _commit(Map<String, dynamic> payload, Object? id) async {
    try {
      final decoded = jsonDecode('${payload['configJsonString'] ?? '{}'}');
      _config = decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
      if (_courses.isEmpty) {
        await _deliver(id, false);
        return;
      }
      final parsed = parseScheduleExchange(
        jsonEncode({
          'courses': _courses,
          'timeSlots': _slots,
          'config': _config,
        }),
      );
      final store = context.read<SettingsStore>();
      final existing = store.schedule;
      if (existing != null && existing.courses.isNotEmpty) {
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('替换当前课表？'),
            content: Text(
              '教务识别到 ${parsed.courseCount} 个课程时段。替换后会清除旧的手动调课与隐藏记录。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('替换并导入'),
              ),
            ],
          ),
        );
        if (confirmed != true) {
          _notice('已取消导入，原课表未改变');
          await _deliver(id, false);
          return;
        }
      }
      await store.importSchedule(
        parsed.data,
        semesterStart: parsed.semesterStart,
      );
      _committed = true;
      _notice('已从教务系统识别并导入 ${parsed.courseCount} 个课程时段');
      await _deliver(id, true);
    } catch (error) {
      _notice(
        error is FormatException ? '教务课表无法识别：${error.message}' : '课表保存失败，请重试',
        error: true,
      );
      await _deliver(id, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('教务导入')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _url,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _openUrl(),
                    decoration: const InputDecoration(
                      labelText: '教务系统网址',
                      prefixIcon: Icon(Icons.public_rounded),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _pageLoading ? null : _openUrl,
                  child: const Text('打开'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _catalog.isEmpty ? null : _chooseAdapter,
                    icon: const Icon(Icons.warehouse_outlined),
                    label: Text(
                      _catalog.isEmpty
                          ? '教务适配仓库载入中…'
                          : '教务适配仓库（${_catalog.length}）',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '从文件加载自定义适配脚本',
                  onPressed: _pickScript,
                  icon: const Icon(Icons.file_open_outlined),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _running || _pageLoading || _script == null
                      ? null
                      : _run,
                  icon: _running
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: const Text('开始导入'),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.55,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(_status, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: _supported
                ? AndroidView(
                    key: _webKey,
                    viewType: 'czconnect/shiguang-adapter-webview',
                    layoutDirection: TextDirection.ltr,
                    creationParams: {
                      'url': _pageUrl,
                      'channel': _channelName,
                      'account': context.watch<SettingsStore>().account,
                      'password': context.watch<SettingsStore>().password,
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '拾光教务适配脚本需要在 Android 版内置教务网页中运行。当前平台仍可使用“导入课表”读取拾光 JSON。',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
