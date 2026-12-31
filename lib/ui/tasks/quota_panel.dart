import 'dart:async';

import 'package:bao_link/bao_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../link/v3_link_peer.dart' show linkLog;
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/lucide_icon.dart';
import '../widgets/formats.dart';

class QuotaController extends ChangeNotifier {
  QuotaController(this.state, this.desktopId, this.sessionId) {
    _online = state.isOnline(desktopId);
    // The last quota this desktop gave, shown at once while a fresh one loads.
    if (_cache[state]?[desktopId] case final cached?) {
      _providers = [...cached];
      _schedule();
    }
    _readBufferQuota();
    state.addListener(_changed);
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_disposed) notifyListeners();
    });
  }
  final AppState state;
  final String desktopId, sessionId;
  bool busy = false, _unsupported = false, _disposed = false;
  late bool _online;
  List<Map> _providers = [];
  static final _expanded = Expando<Map<String, bool>>();
  static final _cache = Expando<Map<String, List<Map>>>();
  Timer? _minute, _reset;
  bool failed = false;
  bool get unsupported => _unsupported;
  bool get hasCache => _providers.isNotEmpty;

  /// 统一在 [size] 槽位内做光学对齐：实底圆角方（WorkBuddy）留 2dp 边距，
  /// 透明标（Antigravity / Codex）不套白底、放大至 20dp，与同尺寸 Lucide 观感一致。
  static Widget providerIcon(
    BuildContext context,
    String id, {
    double size = 22,
  }) {
    final lower = id.toLowerCase();
    final visual = size - 4;
    final radius = BorderRadius.circular(visual * 0.25);

    final Widget inner;
    if (lower.contains('antigravity')) {
      inner = Image.asset(
        'assets/model_icons/antigravity.png',
        width: size - 2,
        height: size - 2,
        fit: BoxFit.contain,
      );
    } else if (lower.contains('claude') || lower.contains('anthropic')) {
      inner = SvgPicture.asset(
        'assets/model_icons/claude.svg',
        width: size - 2,
        height: size - 2,
        fit: BoxFit.contain,
        colorFilter: const ColorFilter.mode(
          Color(0xFFD97857),
          BlendMode.srcIn,
        ),
      );
    } else if (lower.contains('workbuddy')) {
      inner = ClipRRect(
        borderRadius: radius,
        child: SvgPicture.asset(
          'assets/model_icons/workbuddy.svg',
          width: visual,
          height: visual,
          fit: BoxFit.cover,
        ),
      );
    } else if (lower.contains('codex') ||
        lower.contains('openai') ||
        lower.contains('chatgpt')) {
      inner = SvgPicture.asset(
        'assets/model_icons/codex.svg',
        width: size - 2,
        height: size - 2,
        fit: BoxFit.contain,
      );
    } else {
      return LucideIcon('zap', size: size);
    }
    return SizedBox.square(
      dimension: size,
      child: Center(child: inner),
    );
  }

  static String providerName(String id) {
    final lower = id.toLowerCase();
    return lower.contains('antigravity')
        ? 'Antigravity'
        : (lower.contains('claude') || lower.contains('anthropic'))
        ? 'Claude'
        : lower.contains('workbuddy')
        ? 'WorkBuddy'
        : (lower.contains('codex') ||
              lower.contains('openai') ||
              lower.contains('chatgpt'))
        ? 'Codex'
        : id;
  }

  static String providerLabel(AppState state, String id) {
    final name = providerName(id);
    return state.tr('$name 额度', '$name quota');
  }

  static void _mergeIntoCache(
    AppState state,
    String desktopId,
    List<Map> incoming,
  ) {
    if (incoming.isEmpty) return;
    final map = _cache[state] ??= {};
    final merged = [
      for (final old in map[desktopId] ?? const <Map>[])
        if (!incoming.any((p) => p['id'] == old['id'])) old,
      ...incoming,
    ];
    map[desktopId] = merged;
  }

  static bool isThirdPartyWindow(Map window) {
    final label = '${window['label'] ?? ''}'.toLowerCase();
    return label.contains('claude') ||
        label.contains('anthropic') ||
        label.contains('gpt') ||
        label.contains('openai') ||
        label.contains('chatgpt');
  }

  static bool isSecondaryWindow(String providerId, Map window) {
    if (isThirdPartyWindow(window)) return true;
    final label = '${window['label'] ?? ''}'.trim().toLowerCase();
    if (providerId.toLowerCase().contains('workbuddy') &&
        label.isNotEmpty &&
        label != 'credits' &&
        label != '积分') {
      return true;
    }
    return false;
  }

  static bool isTemporaryCreditWindow(Map window) {
    final label = '${window['label'] ?? ''}'.toLowerCase();
    return label.contains('签到') ||
        label.contains('活动') ||
        label.contains('奖励') ||
        label.contains('临时') ||
        label.contains('一次性') ||
        label.contains('checkin') ||
        label.contains('check-in') ||
        label.contains('bonus') ||
        label.contains('one-time');
  }

  static List<Map> visibleWindows(String providerId, List<Map> windows) {
    if (!providerId.toLowerCase().contains('workbuddy')) return windows;
    final core = windows.where((w) => !isTemporaryCreditWindow(w)).toList();
    return core.isNotEmpty ? core : windows;
  }

  static String? _summaryFor(AppState state, Map provider) {
    final accounts = (provider['accounts'] as List? ?? []).whereType<Map>();
    final current =
        accounts.where((a) => a['current'] == true).firstOrNull ??
        accounts.firstOrNull;
    if (current == null) return null;
    final rawWindows = (current['windows'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final providerId = '${provider['id'] ?? ''}';
    final filtered = visibleWindows(providerId, rawWindows);
    final primary = filtered
        .where((w) => !isSecondaryWindow(providerId, w))
        .toList();
    final windows = primary.isNotEmpty ? primary : filtered;
    final parts = [
      for (final w in windows)
        if (w['leftPercent'] is num)
          () {
            final label = switch (w['minutes']) {
              300 => state.tr('5 小时', '5h'),
              10080 => state.tr('每周', 'Weekly'),
              _ => switch (w['label']) {
                  final String s when s.trim().isNotEmpty => s.trim(),
                  _ => state.tr('每周', 'Weekly'),
                },
            };
            return '$label${state.tr('剩', ' left ')} ${(w['leftPercent'] as num).round()}%';
          }(),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// 从内存缓存与当前会话实时额度中合并出所有可用 provider 摘要（不发起网络请求）。
  static List<({String id, String name, String title, String? summary})>
  cachedProviders(
    AppState state,
    String desktopId, {
    Object? activeQuota,
  }) {
    if (activeQuota != null) {
      final normalized = _normalizeQuota(activeQuota);
      _mergeIntoCache(state, desktopId, normalized);
    }
    for (final ref in state.sessions) {
      if (ref.desktopId != desktopId) continue;
      final quota = state.peekBuffer(desktopId, ref.session.id)?.quota;
      if (quota == null) continue;
      final normalized = _normalizeQuota(quota);
      _mergeIntoCache(state, desktopId, normalized);
    }
    final providers = _cache[state]?[desktopId];
    if (providers == null || providers.isEmpty) return const [];
    final list = [
      for (final p in providers)
        if (p['id'] is String && (p['id'] as String).isNotEmpty)
          if (_summaryFor(state, p) case final summary?)
            (
              id: p['id'] as String,
              name: providerName(p['id'] as String),
              title: providerLabel(state, p['id'] as String),
              summary: summary,
            ),
    ];
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// 从内存缓存里读出上一轮额度摘要（不发起网络请求）。
  static String? cachedSummary(AppState state, String desktopId) {
    final providers = _cache[state]?[desktopId];
    if (providers == null || providers.isEmpty) return null;
    return _summaryFor(state, providers.first);
  }

  List<String> get providerIds => [
    for (final p in _providers)
      if (p['id'] is String && (p['id'] as String).isNotEmpty)
        p['id'] as String,
  ];
  bool isOpen(String provider) =>
      (_expanded[state] ??= {})['$desktopId/$provider'] ?? false;
  void toggle(String provider) {
    final values = _expanded[state] ??= {};
    values['$desktopId/$provider'] = !isOpen(provider);
    notifyListeners();
  }

  void _schedule() {
    _reset?.cancel();
    final now = DateTime.now();
    final times = <DateTime>[];
    for (final provider in _providers) {
      for (final account in accounts(provider['id'] as String)) {
        for (final window
            in (account['windows'] as List? ?? []).whereType<Map>()) {
          if (window['resetsAt'] case final num at) {
            final reset = DateTime.fromMillisecondsSinceEpoch(at.toInt())
                .add(const Duration(seconds: 2));
            if (reset.isAfter(now)) times.add(reset);
          }
        }
      }
    }
    times.sort();
    if (times.isNotEmpty) {
      _reset = Timer(times.first.difference(now), () => load(refresh: true));
    }
  }

  List<Map> accounts(String provider) =>
      (_providers
                      .where((entry) => entry['id'] == provider)
                      .firstOrNull?['accounts']
                  as List? ??
              [])
          .whereType<Map>()
          .toList();
  void _changed() {
    final online = state.isOnline(desktopId);
    if (online && !_online) {
      _unsupported = false;
      load();
    }
    _online = online;
    _readBufferQuota();
  }

  void _readBufferQuota() {
    final quotaData = state.peekBuffer(desktopId, sessionId)?.quota;
    if (quotaData != null) {
      final normalized = _normalizeQuota(quotaData);
      if (normalized.isNotEmpty) {
        _logQuota('buffer', normalized);
        _mergeIntoCache(state, desktopId, normalized);
        _providers = [...(_cache[state]?[desktopId] ?? normalized)];
        _schedule();
        if (!_disposed) notifyListeners();
      }
    }
  }

  static void _logQuota(String source, List<Map> providers) {
    for (final p in providers) {
      final id = '${p['id'] ?? ''}';
      final accs = (p['accounts'] as List? ?? []).whereType<Map>().toList();
      final wins = [
        for (final a in accs)
          for (final w in (a['windows'] as List? ?? []).whereType<Map>())
            '${w['label'] ?? w['minutes'] ?? '?'}:${w['leftPercent']}',
      ];
      linkLog('quota($source) provider=$id accounts=${accs.length} windows=[${wins.join(',')}]');
    }
  }

  static List<Map> _normalizeQuota(Object? raw) {
    if (raw is! Map) return const [];
    if (raw['providers'] is List) {
      return (raw['providers'] as List)
          .whereType<Map>()
          .map(_normalizeProvider)
          .toList();
    }
    if (raw['accounts'] is List) {
      return [_normalizeProvider(raw)];
    }
    return const [];
  }

  static Map _normalizeProvider(Map raw) {
    final providerId =
        raw['id'] as String? ?? raw['provider'] as String? ?? 'anthropic';
    final accountsList = (raw['accounts'] as List? ?? []).whereType<Map>();
    return {
      'id': providerId,
      'accounts': accountsList.map((acc) {
        final name = acc['displayName'] ?? acc['name'] ?? acc['id'] ?? '';
        final windows = (acc['windows'] as List? ?? []).whereType<Map>().map((w) {
          final label = (w['label'] is String && (w['label'] as String).isNotEmpty)
              ? w['label'] as String
              : (w['name'] is String && (w['name'] as String).isNotEmpty)
              ? w['name'] as String
              : null;
          return {
            'minutes': w['minutes'] ?? 300,
            'leftPercent': w['leftPercent'] ?? w['left'] ?? 0,
            'resetsAt': w['resetsAt'] ?? w['resets'],
            'label': ?label,
          };
        }).toList();
        return {
          'id': acc['id'] ?? name,
          'displayName': name,
          if (acc['plan'] != null) 'plan': acc['plan'],
          'current': acc['current'] == true,
          'enabled': acc['enabled'] ?? (acc['off'] != true),
          if (acc['limitedUntil'] != null || acc['until'] != null)
            'limitedUntil': acc['limitedUntil'] ?? acc['until'],
          if (acc['at'] != null) 'at': acc['at'],
          'windows': windows,
        };
      }).toList(),
    };
  }

  Future<void> load({String? provider, bool refresh = false}) async {
    if (busy || _unsupported) return;
    busy = true;
    failed = false;
    notifyListeners();
    try {
      final result = await state
          .request(desktopId, LinkMethods.quota, {
            'session': sessionId,
            'provider': ?provider,
            if (refresh) 'refresh': true,
          })
          .timeout(const Duration(seconds: 25));
      if (_disposed) return;
      final incoming = _normalizeQuota(result);
      if (incoming.isNotEmpty) {
        _logQuota('rpc', incoming);
        _mergeIntoCache(state, desktopId, incoming);
        _providers = [...(_cache[state]?[desktopId] ?? incoming)];
        _schedule();
      } else {
        _readBufferQuota();
      }
    } catch (error) {
      _unsupported =
          error is LinkRemoteException &&
          (error.code == 'unknown' || error.code == 'unsupported');
      failed = !_unsupported;
      if (_unsupported) {
        _reset?.cancel();
        _providers = [];
        _cache[state]?.remove(desktopId);
      }
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
    if (!refresh && !_disposed && !_unsupported && !failed) {
      final now = DateTime.now();
      final stale = _providers
          .where((entry) => provider == null || entry['id'] == provider)
          .any((entry) {
            final current = accounts(entry['id'] as String)
                .where((account) => account['current'] == true)
                .firstOrNull;
            final at = current?['at'];
            return at is! num ||
                now.difference(
                      DateTime.fromMillisecondsSinceEpoch(at.toInt()),
                    ) >
                    const Duration(minutes: 5);
          });
      if ((_providers.isEmpty && provider != null) || stale) {
        await load(provider: provider, refresh: true);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _minute?.cancel();
    _reset?.cancel();
    state.removeListener(_changed);
    super.dispose();
  }
}

class QuotaPanel extends StatefulWidget {
  const QuotaPanel({
    super.key,
    required this.controller,
    required this.provider,
    required this.title,
    this.alwaysExpanded = false,
  });
  final QuotaController controller;
  final String provider, title;

  /// 直接展开账号进度条，隐藏顶部折叠标题与摘要行。
  final bool alwaysExpanded;
  @override
  State<QuotaPanel> createState() => _QuotaPanelState();
}

class _QuotaPanelState extends State<QuotaPanel> {
  int _page = 0;
  bool get _open => widget.controller.isOpen(widget.provider);
  String tr(String zh, String en) => widget.controller.state.tr(zh, en);
  DateTime? _time(Object? value) => value is num
      ? DateTime.fromMillisecondsSinceEpoch(value.toInt()).toLocal()
      : null;
  String _clock(DateTime value) => formatClock(value);
  Widget _windowRow(BuildContext context, Map window, TextStyle ink, TextStyle meta) {
    final colors = Theme.of(context).colorScheme;
    final left = ((window['leftPercent'] as num?)?.toDouble() ?? 0).clamp(0, 100);
    final barColor = left <= 10
        ? colors.error
        : left <= 30
        ? MobileTheme.statusColorsOf(context).warning
        : MobileTheme.statusColorsOf(context).success;
    final valueColor = left <= 30 ? barColor : colors.onSurface;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _windowLabel(window),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ink,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tr('剩 ${left.round()}%', '${left.round()}% left'),
                style: MobileTheme.metaStyleOf(context, color: valueColor)
                    .copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: left / 100,
              color: barColor,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
          if (_time(window['resetsAt']) case final reset?)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(_reset(reset), style: meta),
            ),
        ],
      ),
    );
  }

  String _windowLabel(Map window, {bool compact = false}) =>
      switch (window['minutes']) {
        300 => compact ? tr('5 小时', '5h') : tr('5 小时', '5 hours'),
        10080 => tr('每周', 'Weekly'),
        _ => switch (window['label']) {
            final String s when s.trim().isNotEmpty => s.trim(),
            _ => tr('每周', 'Weekly'),
          },
      };
  String _reset(DateTime value) {
    final span = value.difference(DateTime.now());
    if (span.isNegative) return tr('即将重置', 'Resetting soon');
    if (span.inHours < 24) {
      return tr(
        '${span.inHours} 小时 ${span.inMinutes % 60} 分钟后重置',
        'Resets in ${span.inHours}h ${span.inMinutes % 60}m',
      );
    }
    return tr(
      '${value.month}/${value.day} ${_clock(value)} 重置',
      'Resets ${value.month}/${value.day} ${_clock(value)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accounts = widget.controller.accounts(widget.provider);
    if (accounts.isEmpty) {
      final meta = MobileTheme.metaStyleOf(context);
      // Name and note on one line: with no numbers under it, a second line
      // only pushed the models apart.
      return Row(
        children: [
          Flexible(
            child: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (widget.controller.unsupported) ...[
            const SizedBox(width: MobileSpace.sm),
            Flexible(
              child: Text(
                tr('此电脑不支持额度查询', 'This desktop does not support quota queries'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: meta,
              ),
            ),
          ],
          if (widget.controller.failed) ...[
            const SizedBox(width: MobileSpace.sm),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      tr('额度查询失败', 'Quota query failed'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: meta,
                    ),
                  ),
                  TextButton(
                    onPressed: widget.controller.busy
                        ? null
                        : () => widget.controller.load(refresh: true),
                    child: Text(tr('重试', 'Retry')),
                  ),
                ],
              ),
            ),
          ],
        ],
      );
    }
    final current = accounts
        .where((account) => account['current'] == true)
        .firstOrNull;
    final rawWindows = (current?['windows'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final filteredWindows = QuotaController.visibleWindows(
      widget.provider,
      rawWindows,
    );
    final primaryWindows =
        filteredWindows.where((w) => !QuotaController.isThirdPartyWindow(w)).toList();
    final windows = primaryWindows.isNotEmpty ? primaryWindows : filteredWindows;
    var summary = windows
        .map(
          (window) =>
              '${_windowLabel(window, compact: true)}${tr('剩', ' left ')} ${(window['leftPercent'] as num).round()}%',
        )
        .join(' · ');
    if (accounts.length > 1) {
      var name = '${current?['displayName'] ?? ''}'.split('@').first;
      if (name.length > 15) name = '${name.substring(0, 15)}…';
      final enabled = accounts
          .where((account) => account['enabled'] != false)
          .toList();
      final available = enabled
          .where(
            (account) =>
                _time(account['limitedUntil'])?.isAfter(DateTime.now()) != true,
          )
          .length;
      summary = '$name · $summary · 可用 $available/${enabled.length}';
    }

    final meta = MobileTheme.metaStyleOf(context);
    final ink = MobileTheme.metaStyleOf(context, color: colors.onSurface);
    final updated = accounts
        .map((account) => _time(account['at']))
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.alwaysExpanded)
          Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => widget.controller.toggle(widget.provider),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: AnimatedRotation(
                              key: const ValueKey('quota-chevron'),
                              turns: _open ? 0.25 : 0,
                              duration: const Duration(milliseconds: 150),
                              child: LucideIcon(
                                'chevron-right',
                                size: 16,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Its own line: beside the title it lost the numbers.
                      if (summary.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: MobileTheme.metaStyleOf(
                              context,
                              color: quotaColor(
                                context,
                                windows,
                                summary: true,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: tr('刷新额度', 'Refresh quota'),
              onPressed: widget.controller.busy
                  ? null
                  : () => widget.controller.load(
                      provider: widget.provider,
                      refresh: true,
                    ),
              icon: widget.controller.busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const LucideIcon('refresh-cw', size: 20),
            ),
          ],
        ),
        // Whole, in the sheet's own scroll: no box scrolling inside it.
        if (widget.alwaysExpanded || _open) ...[
          Builder(
            builder: (context) {
              final safePage = _page.clamp(0, accounts.length - 1);
              final account = accounts[safePage];
              final accWindows = QuotaController.visibleWindows(
                widget.provider,
                (account['windows'] as List? ?? []).whereType<Map>().toList(),
              );
              final mainWins = accWindows
                  .where((w) => !QuotaController.isSecondaryWindow(widget.provider, w))
                  .toList();
              final thirdWins = accWindows
                  .where((w) => QuotaController.isSecondaryWindow(widget.provider, w))
                  .toList();
              final splitThird = mainWins.isNotEmpty && thirdWins.isNotEmpty;
              final isAntigravity = widget.provider
                  .toLowerCase()
                  .contains('antigravity');
              final primaryTitle = (splitThird && isAntigravity)
                  ? 'Gemini'
                  : '${account['displayName'] ?? account['id']}';
              final accountSub = (splitThird && isAntigravity)
                  ? '${account['displayName'] ?? account['id']}'
                  : null;
              void switchPage(int next) {
                final clamped = next.clamp(0, accounts.length - 1);
                if (clamped == safePage) return;
                widget.controller.state.haptic('selection');
                setState(() => _page = clamped);
              }

              return GestureDetector(
                onHorizontalDragEnd: accounts.length > 1
                    ? (details) {
                        final v = details.primaryVelocity ?? 0;
                        if (v < -200) switchPage(safePage + 1);
                        if (v > 200) switchPage(safePage - 1);
                      }
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(MobileSizes.radius),
                        border: Border.all(
                          color: colors.outlineVariant,
                          width: .5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  primaryTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (account['plan'] case final String plan)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(plan, style: meta),
                                ),
                              if (account['current'] == true) ...[
                                const Spacer(),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.primary.withValues(alpha: .12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    tr('当前使用', 'In use'),
                                    style: MobileTheme.metaStyleOf(
                                      context,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (accountSub != null && accountSub.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                accountSub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ink,
                              ),
                            ),
                          if (account['enabled'] == false)
                            Text(tr('已停用', 'Disabled'), style: meta),
                          if (_time(account['limitedUntil']) case final until?
                              when until.isAfter(DateTime.now()))
                            Text(
                              tr(
                                '${DateUtils.isSameDay(until, DateTime.now()) ? '' : '${until.month}/${until.day} '}${_clock(until)} 恢复',
                                'Available ${_clock(until)}',
                              ),
                              style: MobileTheme.metaStyleOf(
                                context,
                                color: colors.error,
                              ),
                            ),
                          for (final window in (splitThird ? mainWins : accWindows))
                            _windowRow(context, window, ink, meta),
                          if (account['error'] case final String error)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                error,
                                style: MobileTheme.metaStyleOf(
                                  context,
                                  color: colors.error,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (splitThird)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(MobileSizes.radius),
                          border: Border.all(
                            color: colors.outlineVariant,
                            width: .5,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              widget.provider.toLowerCase().contains('antigravity')
                                  ? 'Claude and GPT'
                                  : widget.provider.toLowerCase().contains('workbuddy')
                                  ? tr('其他积分', 'Other credits')
                                  : tr('第三方模型', 'Third-party models'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            for (final window in thirdWins)
                              _windowRow(context, window, ink, meta),
                          ],
                        ),
                      ),
                    if (accounts.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < accounts.length; i++)
                              GestureDetector(
                                onTap: () => switchPage(i),
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 4,
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    width: i == safePage ? 14 : 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: i == safePage
                                          ? colors.primary
                                          : colors.outlineVariant,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          if (updated != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                tr(
                  widget.controller.busy
                      ? '正在刷新…'
                      : widget.controller.failed
                      ? '刷新失败，显示的是 ${_clock(updated)} 的数据'
                      : '上次更新 ${DateUtils.isSameDay(updated, DateTime.now()) ? '' : '${updated.month}/${updated.day} '}${_clock(updated)}',
                  widget.controller.busy
                      ? 'Refreshing…'
                      : 'Last updated ${_clock(updated)}',
                ),
                style: meta,
              ),
            ),
        ],
      ],
    );
  }
}

Color quotaColor(
  BuildContext context,
  List<Map> windows, {
  bool summary = false,
}) {
  final left = windows
      .map((window) => (window['leftPercent'] as num).toDouble())
      .fold<double>(100, (a, b) => a < b ? a : b);
  if (left <= 10) return Theme.of(context).colorScheme.error;
  if (left <= 30) {
    return MobileTheme.statusColorsOf(context).warning;
  }
  return summary
      ? Theme.of(context).colorScheme.onSurfaceVariant
      : MobileTheme.statusColorsOf(context).success;
}
