import 'dart:async';
import 'dart:convert';

import 'package:bao_link/bao_link_io.dart';
import 'package:bao_link/v3.dart';
import 'package:bao_proto/bao_proto.dart';
import 'package:flutter/foundation.dart';

/// 连接层诊断日志：输出到 Android logcat (`flutter` tag)，不记录令牌或正文。
void linkLog(String message) => debugPrint('[baocodex-link] $message');

String shortPeerId(String id) => id.length <= 8 ? id : id.substring(0, 8);

/// 手机端对已连接会话的统一抽象。
/// 真机连接走纯 `baocode/v3`（[V3PhonePeer]），单元测试注入的内存替身走 [V2PhonePeer]。
abstract interface class PhonePeer {
  String get remoteId;
  Future<LinkPath> readPath();
  Stream<LinkPath> get pathUpdates;
  Stream<LinkEvent> get events;
  Future<void> get done;

  Future<Object?> call(
    String method, [
    Map<String, Object?> params = const {},
    Duration timeout = const Duration(seconds: 30),
  ]);

  Future<Object?> fetch(
    String method, [
    Map<String, Object?> params = const {},
    Duration timeout = const Duration(seconds: 30),
  ]);

  Future<Object?> callWithPieces(
    String method,
    Map<String, Object?> params,
    int size,
    Stream<Uint8List> pieces, [
    Duration timeout = const Duration(seconds: 30),
  ]);

  Future<Object?> probe(Duration timeout);

  Future<void> close();
}

/// 旧版 `LinkPeer` 包装，仅供单元测试的内存 `LinkNode` 替身使用。
final class V2PhonePeer implements PhonePeer {
  V2PhonePeer(this._peer);

  final LinkPeer _peer;

  @override
  String get remoteId => _peer.connection.remote;

  @override
  Future<LinkPath> readPath() => _peer.connection.path();

  @override
  Stream<LinkPath> get pathUpdates => _peer.connection.paths;

  @override
  Stream<LinkEvent> get events => _peer.events;

  @override
  Future<void> get done => _peer.done;

  @override
  Future<Object?> call(
    String method, [
    Map<String, Object?> params = const {},
    Duration timeout = const Duration(seconds: 30),
  ]) => _peer.call(method, params, timeout);

  @override
  Future<Object?> fetch(
    String method, [
    Map<String, Object?> params = const {},
    Duration timeout = const Duration(seconds: 30),
  ]) => _peer.fetch(method, params, timeout);

  @override
  Future<Object?> callWithPieces(
    String method,
    Map<String, Object?> params,
    int size,
    Stream<Uint8List> pieces, [
    Duration timeout = const Duration(seconds: 30),
  ]) => _peer.callWithPieces(method, params, size, pieces, timeout: timeout);

  @override
  Future<Object?> probe(Duration timeout) => _peer.probe(timeout);

  @override
  Future<void> close() => _peer.close();
}

/// 纯 `baocode/v3` 会话适配器，对接电脑端 `V3WorkspaceService` 的 `fallbackRpcHandler`
/// 和 `legacyEvent`（订阅号 `6`）事件推送。
final class V3PhonePeer implements PhonePeer {
  V3PhonePeer._(this._connection, this._peer, {this.mirror}) {
    _pushSub = _peer.subscribePush(legacyEventSubscriptionId).listen(
      _onPushMessage,
      onError: (Object _) {},
    );
    unawaited(
      _connection.closed.then((_) {
        _finish();
      }),
    );
  }

  /// 与电脑端 `V3PushSubscriptions.legacyEvent` 保持一致。
  static const int legacyEventSubscriptionId = 6;

  factory V3PhonePeer.connect(
    IrohV3Connection connection, {
    LinkSessionMirror? mirror,
  }) {
    final peer = V3Peer(connection: connection);
    return V3PhonePeer._(connection, peer, mirror: mirror);
  }

  final IrohV3Connection _connection;
  final V3Peer _peer;
  final LinkSessionMirror? mirror;
  final _events = StreamController<LinkEvent>.broadcast();
  final _done = Completer<void>();
  StreamSubscription<V3PushMessage>? _pushSub;
  bool _closed = false;

  void _onPushMessage(V3PushMessage message) {
    if (_closed || _events.isClosed) return;
    if (message.method.isNotEmpty && message.method != 'legacy.event') return;
    try {
      final decoded = jsonDecode(utf8.decode(message.payload));
      if (decoded is Map) {
        final name = decoded['event'];
        if (name is String) {
          final data = decoded['data'];
          final m = mirror;
          if (name == LinkEvents.session &&
              data is Map<String, Object?> &&
              m != null) {
            if (m.stale(data)) return;
            final whole = m.apply(data);
            _logPermissionChoices('delta', whole);
            _events.add(
              whole == null
                  ? LinkEvent(LinkEvents.resync, {'session': data['session']})
                  : LinkEvent(name, whole),
            );
            return;
          }
          _events.add(LinkEvent(name, data));
        }
      }
    } on Object {
      // 忽略无法解析的推送帧，避免中断整个事件流。
    }
  }

  void _finish([String reason = 'closed']) {
    if (_closed) return;
    _closed = true;
    linkLog('v3 closed remote=${shortPeerId(_connection.remote)} reason=$reason');
    unawaited(_pushSub?.cancel());
    _pushSub = null;
    if (!_events.isClosed) {
      unawaited(_events.close());
    }
    if (!_done.isCompleted) {
      _done.complete();
    }
  }

  @override
  String get remoteId => _connection.remote;

  @override
  Future<LinkPath> readPath() => _connection.linkPath();

  @override
  Stream<LinkPath> get pathUpdates => _connection.linkPaths;

  @override
  Stream<LinkEvent> get events => _events.stream;

  @override
  Future<void> get done => _done.future;

  @override
  Future<Object?> call(
    String method, [
    Map<String, Object?> params = const {},
    Duration timeout = const Duration(seconds: 30),
  ]) async {
    if (_closed) throw const LinkClosedException('closed');
    final m = mirror;
    if (method == LinkMethods.open && params['have'] == null) {
      if ((m, params['session']) case (final mirror?, final String id)) {
        if (mirror.have(id) case final have?) {
          params = {...params, 'have': have};
        }
      }
    }
    if (method == LinkMethods.close && params['session'] is String) {
      m?.closed(params['session']! as String);
    }
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(params)));
    try {
      final response = await _peer.callRpc(method, bytes, timeout: timeout);
      if (response.payload.isEmpty) return null;
      var result = jsonDecode(utf8.decode(response.payload));
      if (result is Map &&
          result.length == 1 &&
          result.containsKey('result')) {
        result = result['result'];
      }
      if (m != null && !_closed && !_events.isClosed) {
        switch ((method, result)) {
          case (LinkMethods.open, _):
            final session = params['session'];
            final update =
                result is Map<String, Object?> && result['session'] == session
                ? result
                : <String, Object?>{'session': session};
            final whole = m.opened(update);
            _logPermissionChoices('open', whole);
            final event = whole != null
                ? LinkEvent(LinkEvents.session, whole)
                : LinkEvent(LinkEvents.resync, {'session': session});
            _events.add(event);
            result = event.name == LinkEvents.session ? event.data : null;
          case (LinkMethods.earlier, final Map<String, Object?> map)
              when map['items'] is List<Object?>:
            if (params['session'] case final String session) {
              final items = map['items']! as List<Object?>;
              m.earlier(session, items);
              _events.add(
                LinkEvent(LinkEvents.earlier, {
                  'session': session,
                  'items': items,
                  'earlier': map['earlier'],
                }),
              );
            }
        }
      }
      return result;
    } on V3ClosedException catch (error) {
      linkLog('v3 rpc closed method=$method reason=${error.reason}');
      throw LinkClosedException(error.reason);
    } on V3ProtocolException catch (error) {
      linkLog(
        'v3 rpc error method=$method code=${error.code.name} msg=${error.message}',
      );
      if (error.code == ErrorCode.ERROR_CODE_DEADLINE_EXCEEDED &&
          error.message.startsWith('RPC $method timed out after ')) {
        throw TimeoutException('$method took too long', timeout);
      }
      throw LinkRemoteException(_mapErrorCode(error.code), error.message);
    } on FormatException catch (error) {
      linkLog('v3 rpc decode error method=$method msg=${error.message}');
      throw LinkRemoteException('failed', error.message);
    }
  }

  @override
  Future<Object?> fetch(
    String method, [
    Map<String, Object?> params = const {},
    Duration timeout = const Duration(seconds: 30),
  ]) => call(method, params, timeout);

  @override
  Future<Object?> callWithPieces(
    String method,
    Map<String, Object?> params,
    int size,
    Stream<Uint8List> pieces, [
    Duration timeout = const Duration(seconds: 30),
  ]) => Future.error(
    const LinkRemoteException(
      LinkErrors.unsupported,
      'Pieces stream is not supported over v3 RPC',
    ),
  );

  @override
  Future<Object?> probe(Duration timeout) async {
    if (_closed) throw const LinkClosedException('closed');
    try {
      final rtt = await _peer.ping(timeout: timeout);
      linkLog(
        'v3 ping ok remote=${shortPeerId(_connection.remote)} rtt=${rtt.inMilliseconds}ms',
      );
      return null;
    } on V3ClosedException catch (error) {
      linkLog(
        'v3 ping closed remote=${shortPeerId(_connection.remote)} reason=${error.reason}',
      );
      throw LinkClosedException(error.reason);
    } on V3ProtocolException catch (error) {
      linkLog(
        'v3 ping error remote=${shortPeerId(_connection.remote)} code=${error.code.name} msg=${error.message}',
      );
      if (error.code == ErrorCode.ERROR_CODE_DEADLINE_EXCEEDED) {
        throw TimeoutException('ping took too long', timeout);
      }
      throw LinkRemoteException(_mapErrorCode(error.code), error.message);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _finish();
    await _peer.close();
  }

  static void _logPermissionChoices(String source, Map<String, Object?>? whole) {
    final choices = whole?['choices'];
    if (choices is! List) return;
    for (final c in choices) {
      if (c is Map && c['kind'] == 'permission') {
        final ids = [
          for (final o in (c['options'] as List? ?? const []))
            if (o is Map && o['id'] != null) '${o['id']}',
        ];
        linkLog(
          'choices($source) permission selected=${c['selected']} options=[${ids.join(',')}]',
        );
      }
    }
  }

  static String _mapErrorCode(ErrorCode code) => switch (code) {
    ErrorCode.ERROR_CODE_UNPAIRED ||
    ErrorCode.ERROR_CODE_REVOKED => LinkErrors.unpaired,
    ErrorCode.ERROR_CODE_BAD_TOKEN => LinkErrors.badToken,
    ErrorCode.ERROR_CODE_NOT_PAIRING => LinkErrors.notPairing,
    ErrorCode.ERROR_CODE_BUSY => LinkErrors.busy,
    ErrorCode.ERROR_CODE_REJECTED => LinkErrors.rejected,
    ErrorCode.ERROR_CODE_UNKNOWN_METHOD => LinkErrors.unknown,
    ErrorCode.ERROR_CODE_UNSUPPORTED => LinkErrors.unsupported,
    ErrorCode.ERROR_CODE_NOT_FOUND => LinkErrors.notFound,
    ErrorCode.ERROR_CODE_DEADLINE_EXCEEDED => LinkErrors.unreachable,
    _ => 'failed',
  };
}
