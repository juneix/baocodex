import 'dart:convert';
import 'dart:typed_data';

import '../chat/chat_models.dart';
import '../chat/reply_suggestions.dart';

/// The history's items as JSON, for the phones paired with the desktop
/// (see `package:bao_link`). The phone has this file as it is (its
/// lib/link/chat_codec.dart), over its copy of chat_models.dart.
abstract final class ChatCodec {
  /// What a tool's or a command's output keeps, at most: the phone shows it
  /// on demand, and a build's log would weigh on every update.
  static const maxOutput = 64 * 1024;

  // --- Bots ------------------------------------------------------------------

  /// The tag the app's messages to a bot are wrapped in: what happened to
  /// the user's agents, for it to tell of. Not the user's words: shown as
  /// a note.
  static const botEventTag = 'bao-event';

  /// The bot's tool that sends a picture: a file's, which it answers with
  /// (the item's images), or one on the web (its input's `url`).
  static const botImageTool = 'bot_send_image';

  /// The tag a bot wraps each message of its reply in: what it says to the
  /// user. What it writes outside them is not for the user.
  static const botSayTag = 'bot_say';

  /// The tag a bot wraps narration in: what it does or what goes on, told
  /// beside its messages, not said to the user.
  static const botNarrateTag = 'bot_narrate';

  /// The tag a bot wraps one of the user's agents' ids in, to show it in
  /// its chat as a card that opens it.
  static const botCardTag = 'bot_show_chat';

  /// What a bot suggests the user send next, one tag per suggestion.
  static const botSuggestTag = 'bot_suggest';

  /// What a bot sends as a direct message using tool.
  static const botSendTool = 'bot_send';

  static const botToUser = 'user';

  /// What the app told a bot in [item], if it is such a note.
  static String? botEvent(UserMessageItem item) {
    // The pictures that came with it referred to after it, if they are.
    final text = item.text.replaceAll(imageReferencePattern, '').trim();
    const open = '<$botEventTag>', close = '</$botEventTag>';
    if (!text.startsWith(open) || !text.endsWith(close)) return null;
    return text.substring(open.length, text.length - close.length).trim();
  }

  /// [text] (a message of the user's to a bot) without the app's notes
  /// in it: taken up with one, the two are one message.
  static String withoutBotEvents(String text) =>
      text.replaceAll(_botEvents, '').trim();

  static final _botEvents = RegExp(
    '<$botEventTag>.*?</$botEventTag>',
    dotAll: true,
  );

  /// What a bot's reply [text] shows, in order, each once closed: its
  /// messages ([botSayTag]), its narration ([botNarrateTag]) and the
  /// agents it shows ([botCardTag], their ids).
  static List<(String tag, String text)> botParts(String text) => [
    for (final match in _botParts.allMatches(text))
      if (match[2]!.trim() case final part when part.isNotEmpty)
        (match[1]!, part),
  ];

  static final _botParts = RegExp(
    '<($botSayTag|$botNarrateTag|$botCardTag|$botSuggestTag)>(.*?)</\\1>',
    dotAll: true,
  );

  /// What a bot sent directly to the user with a tool call.
  static String? botSentToUser(ToolCallItem item) =>
      item.tool == botSendTool && item.input['to'] == botToUser
          ? item.input['text'] as String?
          : null;

  /// What a bot suggests the user send next ([botSuggestTag]).
  static List<String> botSuggestions(String text) => {
    for (final match in _botSuggestions.allMatches(text))
      for (final line in match[1]!.split('\n'))
        if (line.trim() case final said
            when said.isNotEmpty && said.length <= 120)
          said,
  }.take(3).toList();

  static final _botSuggestions = RegExp(
    '<$botSuggestTag>(.*?)</$botSuggestTag>',
    dotAll: true,
  );

  static bool hasBotMarkup(String text) => _botMarkup.hasMatch(text);
  static final _botMarkup = RegExp(
    r'<\/?(?:bot_say|bot_narrate|bot_show_chat|bot_next|bot_suggest|bao-event)(?=[\s>])',
  );

  static String withoutVoiceCues(String text) =>
      text.replaceAll(_voiceCue, '').trim();
  static final _voiceCue = RegExp(r'\[[a-zA-Z0-9_\s-]+\]');

  static String botVisibleText(String text) => hasBotMarkup(text)
      ? [
          for (final (tag, part) in botParts(text))
            if (tag != botCardTag && tag != botSuggestTag) withoutVoiceCues(part),
        ].where((s) => s.isNotEmpty).join('\n')
      : withoutVoiceCues(text);

  /// The picture on the web [item] sent, if it is the bot's tool that did.
  static String? botImageUrl(ToolCallItem item) =>
      switch (_botInput(item, botImageTool, 'url')) {
        final String url
            when item.status != ToolStatus.failed &&
                (url.startsWith('https://') || url.startsWith('http://')) =>
          url,
        _ => null,
      };

  static String? _botInput(ToolCallItem item, String tool, String key) =>
      switch (item) {
        ToolCallItem(tool: final named, :final input) when named == tool =>
          switch (input[key]) {
            final String value when value.isNotEmpty => value,
            _ => null,
          },
        _ => null,
      };

  /// The sticker a message of the user's ([text], its pictures' references
  /// aside) is, if it is one.
  static String? sticker(String text) => _stickerText.firstMatch(
    text.replaceAll(imageReferencePattern, '').trim(),
  )?[1];

  static final _stickerText = RegExp(r'^\[Sticker: ([\w-]+)\]$');

  static Map<String, Object?> encode(ChatItem item) => switch (item) {
    UserMessageItem() => {
      't': 'user',
      'text': item.text,
      if (item.queued) 'queued': true,
      if (item.images.isNotEmpty) 'images': _images(item.images),
      'worked': ?item.worked?.inMilliseconds,
      if (item.stopped) 'stopped': true,
      'at': ?item.sentAt?.millisecondsSinceEpoch,
      'agent': ?item.fromAgent,
      'agentSession': ?item.fromSession,
      if (item.usage case final usage?)
        'usage': {
          'in': ?usage.inputTokens,
          'out': ?usage.outputTokens,
          'speed': ?usage.tokensPerSecond,
          'cost': ?usage.costUsd,
        },
    },
    AssistantTextItem(:final text, :final suggestions) => {
      't': 'text',
      'text': text,
      if (suggestions.isNotEmpty) 'suggest': suggestions,
    },
    ThinkingItem() => {
      't': 'thinking',
      'text': item.text,
      'tokens': item.tokens,
      'seconds': ?item.seconds,
      'startedAt': ?item.startedAt?.millisecondsSinceEpoch,
    },
    ToolCallItem() => {
      't': 'tool',
      'kind': item.kind.name,
      'target': item.target,
      'detail': ?item.detail,
      'path': ?item.path,
      if (item.results.isNotEmpty) 'results': item.results,
      'label': ?item.label,
      'status': item.status.name,
      'output': ?_head(item.output),
      'tool': ?item.tool,
      // 会话协作的步骤：它牵涉的对话与交过去的内容，行上要能打开它们。
      if (item.input['sessionIds'] case final List ids when ids.isNotEmpty) ...{
        'sessions': [for (final id in ids) if (id is String) id],
        'handed': ?switch (item.input['text']) {
          final String text when text.trim().isNotEmpty => _head(text.trim()),
          _ => null,
        },
      },
      if (_isOutboundAgentMessageTool(item.tool))
        if ({
              'text': ?_nonEmptyHead(
                item.input['text'] ??
                    item.input['body'] ??
                    item.input['message'],
              ),
              'to': ?_nonEmptyString(
                item.input['to'] ??
                    item.input['recipient'] ??
                    item.input['name'],
              ),
            }
            case final agentMsg when agentMsg.isNotEmpty)
          'agentMsg': agentMsg,
      if (item.tool == 'orchestrator_control')
        if ({
              'action': ?_nonEmptyString(item.input['action']),
              'target': ?_nonEmptyString(
                item.input['target'] ?? item.input['name'],
              ),
              'title': ?_nonEmptyString(item.input['title']),
              'model': ?_nonEmptyString(item.input['model']),
              'effort': ?_nonEmptyString(item.input['effort']),
            }
            case final orchCtrl when orchCtrl.isNotEmpty)
          'orchCtrl': orchCtrl,
      'url': ?botImageUrl(item),
      'sent': ?botSentToUser(item),
      // What a browser's call does, for its line to say.
      if (item.kind == ToolKind.browser)
        'browse': {
          'action': ?(item.input['action'] as String?),
          if (item.input['url'] != null) 'url': true,
        },
      // The pictures it returned (an image model's, a file read), but for
      // a failed call's.
      if (item.images.isNotEmpty && item.status != ToolStatus.failed)
        'images': _images(item.images),
      // Pictures under way: how many, and of what shape, for their places
      // to show as big as they will be; once its input has come.
      if (item.kind == ToolKind.image && item.input.containsKey('prompt'))
        'making': {
          'count': switch (item.input['count']) {
            final num count => count.toInt().clamp(1, 4),
            _ => 1,
          },
          'size': ?(item.input['size'] as String?),
          'aspect': ?(item.input['aspect_ratio'] as String?),
        },
    },
    AgentItem() => {
      't': 'agent',
      'description': item.description,
      'id': ?item.id,
      'agentType': ?item.agentType,
      'prompt': ?item.prompt,
      'status': item.status.name,
      'tokens': ?item.tokens,
      'toolUses': ?item.toolUses,
      'lastTool': ?item.lastTool,
      'activity': ?item.activity,
      'startedAt': ?item.startedAt?.millisecondsSinceEpoch,
      'duration': ?item.duration?.inMilliseconds,
      'ranBefore': ?item.ranBefore?.inMilliseconds,
      'model': ?item.model,
      if (item.children.isNotEmpty)
        'children': [for (final child in item.children) encode(child)],
      'result': ?item.result,
      if (item.background) 'background': true,
    },
    NoticeItem(:final compaction) => {
      't': 'notice',
      'kind': item.kind.name,
      'text': item.text,
      if (compaction != null)
        'compaction': {
          if (compaction.auto) 'auto': true,
          if (compaction.tooLong) 'tooLong': true,
          'before': ?compaction.before,
          'after': ?compaction.after,
          'window': ?compaction.window,
        },
    },
    PlanItem() => {
      't': 'plan',
      'path': item.path,
      'round': item.round,
      'title': ?item.title,
      'text': ?item.text,
      'status': item.status.name,
      'writes': item.writes,
      'feedback': ?item.feedback,
    },
    TerminalItem() => {
      't': 'terminal',
      'command': item.command,
      'output': _tail(item.output),
      'description': ?item.description,
      'status': item.status.name,
      if (item.background) 'background': true,
      'startedAt': ?item.startedAt?.millisecondsSinceEpoch,
    },
    CodeDiffItem() => {
      't': 'diff',
      'fileName': item.fileName,
      'directory': item.directory,
      'lines': [
        for (final line in item.lines)
          [line.type.index, line.lineNumber, line.text],
      ],
      'added': item.added,
      'removed': item.removed,
    },
    LiveStatusItem() => {
      't': 'live',
      'label': item.label,
      if (item.whimsical) 'whimsical': true,
      if (!item.visible) 'visible': false,
      // For the phone's line of figures under it, as the footer's here.
      'startedAt': ?item.startedAt?.millisecondsSinceEpoch,
      'tokens': ?item.output?.tokens,
      'speed': ?item.output?.tokensPerSecond,
    },
  };

  /// The item [json] is; null for one of a kind this side does not know
  /// (a newer desktop's).
  static ChatItem? decode(Object? json) {
    if (json is! Map<String, Object?>) return null;
    String text(String key) => json[key] as String? ?? '';
    String? optional(String key) => json[key] as String?;
    int? number(String key) => (json[key] as num?)?.toInt();
    DateTime? time(String key) => switch (number(key)) {
      final ms? => DateTime.fromMillisecondsSinceEpoch(ms),
      null => null,
    };
    Duration? duration(String key) => switch (number(key)) {
      final ms? => Duration(milliseconds: ms),
      null => null,
    };
    T named<T extends Enum>(List<T> values, String key, T fallback) =>
        values.asNameMap()[json[key]] ?? fallback;
    return switch (json['t']) {
      'user' => UserMessageItem(
        text: text('text'),
        queued: json['queued'] == true,
        images: _decodeImages(json['images']),
        worked: duration('worked'),
        stopped: json['stopped'] == true,
        sentAt: time('at'),
        fromAgent: json['agent'] as String?,
        fromSession: json['agentSession'] as String?,
        usage: switch (json['usage']) {
          final Map<String, Object?> usage => TurnUsage(
            inputTokens: (usage['in'] as num?)?.toInt(),
            outputTokens: (usage['out'] as num?)?.toInt(),
            tokensPerSecond: (usage['speed'] as num?)?.toDouble(),
            costUsd: (usage['cost'] as num?)?.toDouble(),
          ),
          _ => null,
        },
      ),
      'text' => AssistantTextItem(
        ReplySuggestions.write(text('text'), [
          for (final said in json['suggest'] as List? ?? const [])
            if (said is String) said,
        ]),
      ),
      'thinking' => ThinkingItem(
        text: text('text'),
        tokens: number('tokens') ?? 0,
        seconds: number('seconds'),
        startedAt: time('startedAt'),
      ),
      'tool' => ToolCallItem(
        kind: named(ToolKind.values, 'kind', ToolKind.other),
        target: text('target'),
        detail: optional('detail'),
        path: optional('path'),
        results: [...?(json['results'] as List?)?.whereType<String>()],
        label: optional('label'),
        status: named(ToolStatus.values, 'status', ToolStatus.succeeded),
        output: optional('output'),
        tool: optional('tool'),
        images: _decodeImages(json['images']),
        input: switch ((json['making'], json['browse'])) {
          _ when json['sent'] is String => {
            'to': botToUser,
            'text': json['sent'],
          },
          _ when json['agentMsg'] is Map => {
            for (final key in const ['text', 'to'])
              if ((json['agentMsg'] as Map)[key] case final String value
                  when value.isNotEmpty)
                key: value,
          },
          _ when json['orchCtrl'] is Map => {
            for (final key in const [
              'action',
              'target',
              'title',
              'model',
              'effort',
            ])
              if ((json['orchCtrl'] as Map)[key] case final String value
                  when value.isNotEmpty)
                key: value,
          },
          _ when json['sticker'] is String => {'sticker': json['sticker']},
          _ when json['url'] is String => {'url': json['url']},
          (final Map<String, Object?> making, _) => {
            'prompt': '',
            'count': ?making['count'],
            'size': ?making['size'],
            'aspect_ratio': ?making['aspect'],
          },
          (_, final Map<String, Object?> browse) => {
            'action': ?browse['action'],
            if (browse['url'] == true) 'url': '',
          },
          _ when json['sessions'] is List || json['handed'] is String => {
            if (json['sessions'] is List)
              'sessionIds': [
                for (final id in json['sessions'] as List)
                  if (id is String) id,
              ],
            if (json['handed'] is String) 'text': json['handed'],
          },
          _ => const {},
        },
      ),
      'agent' => AgentItem(
        description: text('description'),
        id: optional('id'),
        agentType: optional('agentType'),
        prompt: optional('prompt'),
        status: named(CommandStatus.values, 'status', CommandStatus.running),
        tokens: number('tokens'),
        toolUses: number('toolUses'),
        lastTool: optional('lastTool'),
        activity: optional('activity'),
        startedAt: time('startedAt'),
        duration: duration('duration'),
        ranBefore: duration('ranBefore'),
        model: optional('model'),
        children: [
          for (final child in (json['children'] as List?) ?? const [])
            ?decode(child),
        ],
        result: optional('result'),
        background: json['background'] == true,
      ),
      'notice' => NoticeItem(
        named(NoticeKind.values, 'kind', NoticeKind.info),
        text('text'),
        compaction: switch (json['compaction']) {
          final Map<String, Object?> note => CompactionNote(
            auto: note['auto'] == true,
            tooLong: note['tooLong'] == true,
            before: (note['before'] as num?)?.toInt(),
            after: (note['after'] as num?)?.toInt(),
            window: (note['window'] as num?)?.toInt(),
          ),
          _ => null,
        },
      ),
      'plan' => PlanItem(
        path: text('path'),
        round: number('round') ?? 1,
        title: optional('title'),
        text: optional('text'),
        status: named(PlanStatus.values, 'status', PlanStatus.drafting),
        writes: number('writes') ?? 0,
        feedback: optional('feedback'),
      ),
      'terminal' => TerminalItem(
        command: text('command'),
        output: text('output'),
        description: optional('description'),
        status: named(CommandStatus.values, 'status', CommandStatus.succeeded),
        background: json['background'] == true,
        startedAt: time('startedAt'),
      ),
      'diff' => CodeDiffItem(
        fileName: text('fileName'),
        directory: text('directory'),
        lines: [
          for (final line in (json['lines'] as List?) ?? const [])
            if (line case [final int type, final int number, final String text]
                when type >= 0 && type < DiffLineType.values.length)
              DiffLine(DiffLineType.values[type], number, text),
        ],
        added: number('added'),
        removed: number('removed'),
      ),
      'live' => LiveStatusItem(
        text('label'),
        whimsical: json['whimsical'] == true,
        visible: json['visible'] != false,
        startedAt: time('startedAt'),
        output: switch (json['tokens']) {
          final num tokens => TurnOutput(
            tokens: tokens.toInt(),
            tokensPerSecond: (json['speed'] as num?)?.toDouble(),
          ),
          _ => null,
        },
      ),
      _ => null,
    };
  }

  static List<Map<String, Object?>> _images(List<ImageAttachment> images) => [
    for (final image in images)
      {
        'data': base64.encode(image.bytes),
        'type': image.mediaType,
        'name': ?image.name,
        'n': ?image.number,
      },
  ];

  // 附件键与解码字节都用弱引用，不额外延长大图片的存活期。
  static final _decodedImageBytes =
      Expando<({String data, WeakReference<Uint8List> bytes})>();

  static final _imageBytesByContent = <int, WeakReference<Uint8List>>{};

  static Uint8List _imageBytes(Object image, String data) {
    final cached = _decodedImageBytes[image];
    final previous = cached?.bytes.target;
    if (cached?.data == data && previous != null) return previous;
    // 重新同步送来的是新对象：内容相同就用同一份字节，图片缓存才不会重新解码。
    final same = _imageBytesByContent[data.hashCode]?.target;
    final bytes = same != null && base64.encode(same) == data
        ? same
        : base64.decode(data);
    _decodedImageBytes[image] = (data: data, bytes: WeakReference(bytes));
    if (_imageBytesByContent.length >= 256) {
      _imageBytesByContent.removeWhere((_, bytes) => bytes.target == null);
    }
    _imageBytesByContent[data.hashCode] = WeakReference(bytes);
    return bytes;
  }

  static List<ImageAttachment> _decodeImages(Object? json) => [
    for (final image in (json as List?) ?? const [])
      if (image case {'data': final String data, 'type': final String type})
        ImageAttachment.lazy(
          loadBytes: () => _imageBytes(image, data),
          mediaType: type,
          name: image['name'] as String?,
          number: (image['n'] as num?)?.toInt(),
        ),
  ];

  static const _outboundAgentMessageTools = {
    'board_post',
    'SendMessage',
    'send_message',
    'post_message',
  };

  static bool _isOutboundAgentMessageTool(String? tool) =>
      tool != null && _outboundAgentMessageTools.contains(tool);

  static String? _nonEmptyString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _nonEmptyHead(Object? raw) => switch (_nonEmptyString(raw)) {
    final text? => _head(text),
    null => null,
  };

  static String? _head(String? text) => text == null || text.length <= maxOutput
      ? text
      : '${text.substring(0, maxOutput)}\n…';

  static String _tail(String text) => text.length <= maxOutput
      ? text
      : '…\n${text.substring(text.length - maxOutput)}';
}
