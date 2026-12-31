part of 'message_view.dart';

/// 新 agent 的临时 id 不是给人看的，还没标题时也不露出来。
String _agentTitle(AppState state, SessionSummary? session, String id) {
  if (session == null) return id;
  final title = session.title.trim();
  return title.isEmpty ? state.tr('新对话', 'New chat') : session.title;
}

/// 和 Bot 聊天的样子：头像、带尖角的气泡、图片自成一条。
extension _BotMessage on MessageView {
  Widget _botParts(BuildContext context, List<(String, String)> parts) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (tag, text) in parts)
          if (tag == ChatCodec.botSuggestTag)
            // 推荐只给输入框的胶囊，不进对话正文。
            const SizedBox.shrink()
          else if (tag == ChatCodec.botCardTag)
            _BotAgentCard(
              state: state,
              desktopId: desktopId,
              bot: bot!,
              id: text,
              onOpen: onOpenSession,
            )
          else if (tag == ChatCodec.botNarrateTag)
            Padding(
              padding: botContentInsets.add(
                const EdgeInsets.symmetric(vertical: 4),
              ),
              child: _botPart(
                context,
                tag,
                ChatCodec.withoutVoiceCues(text),
              ),
            )
          else
            MessageView(
              state: state,
              desktopId: desktopId,
              item: AssistantTextItem(ChatCodec.withoutVoiceCues(text)),
              bot: bot,
              projectId: projectId,
              sessionId: sessionId,
              onOpenSession: onOpenSession,
            ),
      ],
    );
  }

  Widget _botBubble(BuildContext context, ChatItem value) {
    final user = value is UserMessageItem;
    final text = user
        ? ChatCodec.withoutBotEvents(messageBody(value.text, value.images))
        : (value as AssistantTextItem).text;
    final scheme = Theme.of(context).colorScheme;
    final color = user
        ? botUserBubbleColor(context)
        : scheme.surfaceContainerLow;
    final avatar = user
        ? LetterAvatar(
            state.settings.name.isEmpty ? '我' : state.settings.name,
            image: state.settings.avatar,
            size: 40,
          )
        : BotAvatar(state: state, ref: bot!, size: 40);
    final sticker = ChatCodec.sticker(text);
    final body = sticker != null
        ? StickerView(sticker)
        : user
        ? Text(
            text,
            style: MobileTheme.messageStyleOf(context)
                .copyWith(color: const Color(0xFF111111)),
          )
        // 气泡是白的，里面的代码块要用白底上的浅灰。
        : MobileTheme.reading(context, child: _prose(text, selectable: false));
    void press() {
      state.haptic('selection');
      showBottomSheetPanel<void>(
      context,
      title: state.tr('消息操作', 'Message'),
      closeLabel: state.tr('关闭', 'Close'),
      size: SheetSize.medium,
      builder: (sheetContext) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
        children: [
          ListTile(
            leading: const LucideIcon('copy', size: 20),
            title: Text(state.tr('复制', 'Copy')),
            onTap: () {
              Navigator.pop(sheetContext);
              _copy(context, text, images: user ? value.images : const []);
            },
          ),
          if (sticker == null && text.trim().isNotEmpty && onQuote != null)
            ListTile(
              leading: const LucideIcon('message-square-quote', size: 20),
              title: Text(state.tr('引用', 'Quote')),
              onTap: () {
                Navigator.pop(sheetContext);
                onQuote!(text);
              },
            ),
          if (sticker == null && text.trim().isNotEmpty)
            ListTile(
              leading: const LucideIcon('send', size: 20),
              title: Text(state.tr('转发', 'Forward')),
              onTap: () {
                Navigator.pop(sheetContext);
                showForwardSheet(
                  context,
                  state,
                  desktopId: desktopId,
                  sourceTitle: bot?.bot.name ?? '',
                  snippets: [text],
                );
              },
            ),
          if (sticker == null && text.trim().isNotEmpty && bot != null)
            ListTile(
              leading: const LucideIcon('speech', size: 20),
              title: Text(state.tr('朗读', 'Read aloud')),
              onTap: () {
                Navigator.pop(sheetContext);
                TtsSpeaker.speakForBot(
                  state,
                  desktopId: desktopId,
                  botId: bot!.bot.id,
                  rawText: text,
                );
              },
            ),
          if (sticker == null && text.trim().isNotEmpty)
            ListTile(
              leading: const LucideIcon('share', size: 20),
              title: Text(state.tr('分享', 'Share')),
              onTap: () {
                Navigator.pop(sheetContext);
                saveReplyAsImage(
                  context,
                  state,
                  text: text,
                  title: bot?.bot.name,
                  desktopId: desktopId,
                );
              },
            ),
          if (sticker == null && text.trim().isNotEmpty)
            ListTile(
              leading: const LucideIcon('file-text', size: 20),
              title: Text(state.tr('选择文本', 'Select text')),
              onTap: () {
                Navigator.pop(sheetContext);
                showBottomSheetPanel<void>(
                  context,
                  title: state.tr('选择文本', 'Select text'),
                  closeLabel: state.tr('关闭', 'Close'),
                  size: SheetSize.medium,
                  builder: (selectContext) => SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    child: SelectableText(
                      text,
                      style: MobileTheme.messageStyleOf(context),
                      contextMenuBuilder: (menuContext, editableTextState) {
                        final value = editableTextState.textEditingValue;
                        final sel = value.selection;
                        final selected = sel.isValid && !sel.isCollapsed
                            ? value.text.substring(sel.start, sel.end).trim()
                            : '';
                        return buildChatSelectionMenu(
                          context: context,
                          state: state,
                          desktopId: desktopId,
                          anchors: editableTextState.contextMenuAnchors,
                          snippet: selected.isNotEmpty ? selected : text.trim(),
                          sourceTitle: bot?.bot.name,
                          onCopy: () => editableTextState.copySelection(
                            SelectionChangedCause.toolbar,
                          ),
                          onSelectAll: () => editableTextState.selectAll(
                            SelectionChangedCause.toolbar,
                          ),
                          onClear: editableTextState.hideToolbar,
                          onQuote: onQuote,
                          onDismissContainer: () {
                            if (selectContext.mounted) {
                              Navigator.pop(selectContext);
                            }
                          },
                        );
                      },
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
    }
    final bubble = Flexible(
      child: _BotPressBubble(
        bubbleKey: ValueKey(user ? 'bot-user-bubble' : 'bot-answer-bubble'),
        color: color,
        onLongPress: press,
        child: body,
      ),
    );
    final tail = Transform.translate(
      offset: Offset(user ? -1 : 1, 0),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: CustomPaint(
          size: const Size(6, 10),
          painter: _BubbleTail(color, user),
        ),
      ),
    );
    final words = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisAlignment: user
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: user
            ? [
                const SizedBox(width: 44),
                bubble,
                tail,
                const SizedBox(width: 4),
                avatar,
              ]
            : [
                avatar,
                const SizedBox(width: 4),
                tail,
                bubble,
                const SizedBox(width: 44),
              ],
      ),
    );
    final canSwipeQuote =
        sticker == null && text.trim().isNotEmpty && onQuote != null;
    final row = canSwipeQuote
        ? _SwipeToQuote(
            onHaptic: () => state.haptic('selection'),
            onQuote: () => onQuote!(text),
            child: words,
          )
        : words;
    if (!user || value.images.isEmpty) return row;
    // 图片自成一条，不进气泡；只有图时也不留空气泡。
    return Column(
      children: [
        if (text.isNotEmpty) row,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ImageDeck(
                    key: const ValueKey('bot-user-images'),
                    images: value.images
                        .map(GalleryImage.fromAttachment)
                        .toList(),
                    tr: state.tr,
                    onLongPress: press,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              avatar,
            ],
          ),
        ),
      ],
    );
  }
}

/// Bot 发的对话卡片：标题、状态和项目，点开进那个对话。
class _BotAgentCard extends StatelessWidget {
  const _BotAgentCard({
    required this.state,
    required this.desktopId,
    required this.bot,
    required this.id,
    this.onOpen,
  });

  final AppState state;
  final String desktopId, id;
  final BotRef bot;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final session = state.sessions
        .where(
          (ref) =>
              ref.desktopId == desktopId &&
              (ref.session.id == id || ref.session.alias == id),
        )
        .firstOrNull
        ?.session;
    final title = _agentTitle(state, session, id);
    final project = state.projects
        .where(
          (ref) =>
              ref.desktopId == desktopId && ref.project.id == session?.project,
        )
        .firstOrNull
        ?.project
        .name;
    final status = switch (session?.status) {
      LinkSessionStatus.running => state.tr('[运行中]', '[Running]'),
      LinkSessionStatus.needsInput => state.tr('[等你处理]', '[Needs you]'),
      _ => null,
    };
    final meta = MobileTheme.metaStyleOf(context);
    final card = Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('bot-agent-card'),
        onTap: onOpen == null ? null : () => onOpen!(session?.id ?? id),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: MobileTheme.messageStyleOf(context),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: meta,
                        children: [
                          if (status != null)
                            TextSpan(
                              text: '$status ',
                              style: TextStyle(
                                color: MobileTheme.statusColorsOf(context).info,
                              ),
                            ),
                          if (project != null) TextSpan(text: project),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  LetterAvatar(title, size: 40),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BotAvatar(state: state, ref: bot, size: 40),
          const SizedBox(width: 4),
          Transform.translate(
            offset: const Offset(1, 0),
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: CustomPaint(
                size: const Size(6, 10),
                painter: _BubbleTail(scheme.surfaceContainerLow, false),
              ),
            ),
          ),
          Expanded(child: card),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

/// 长按时提供轻微高亮与缩放反馈，同时保留外层 `BoxDecoration` 供测试与主题一致。
/// Bot 页面专用：手指从右往左滑（←）露出右侧引用图标，过阈值震动回弹并触发引用。
class _SwipeToQuote extends StatefulWidget {
  const _SwipeToQuote({
    required this.onQuote,
    required this.onHaptic,
    required this.child,
  });

  final VoidCallback onQuote;
  final VoidCallback onHaptic;
  final Widget child;

  @override
  State<_SwipeToQuote> createState() => _SwipeToQuoteState();
}

class _SwipeToQuoteState extends State<_SwipeToQuote>
    with SingleTickerProviderStateMixin {
  static const _trigger = 44.0;
  static const _maxDrag = 60.0;

  double _drag = 0;
  bool _triggered = false;
  late final AnimationController _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..addListener(() {
      if (mounted) {
        setState(() => _drag = _snapFrom * (1 - Curves.easeOutCubic.transform(_snap.value)));
      }
    });
  double _snapFrom = 0;

  @override
  void dispose() {
    _snap.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails details) {
    final dx = details.primaryDelta ?? 0;
    if (_drag == 0 && dx >= 0) return;
    _snap.stop();
    final raw = (_drag + dx).clamp(-_maxDrag * 1.35, 0.0);
    // 超过阈值后加一点阻尼，手感更柔和。
    final next = raw < -_trigger
        ? -_trigger - (-raw - _trigger) * 0.35
        : raw;
    final crossed = -next >= _trigger;
    if (crossed && !_triggered) {
      widget.onHaptic();
    }
    setState(() {
      _drag = next.clamp(-_maxDrag, 0.0);
      _triggered = crossed;
    });
  }

  void _end() {
    final fire = _triggered;
    _triggered = false;
    if (_drag != 0) {
      _snapFrom = _drag;
      _snap.forward(from: 0);
    }
    if (fire) widget.onQuote();
  }

  @override
  Widget build(BuildContext context) {
    final progress = (-_drag / _trigger).clamp(0.0, 1.0);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final circleAlpha = _triggered
        ? (dark ? .20 : .13)
        : (dark ? .14 : .08);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: (_) => _end(),
      onHorizontalDragCancel: _end,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          if (progress > 0.02)
            Positioned(
              right: 12,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: _triggered ? 1.05 : 0.7 + 0.3 * progress,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: colors.onSurface.withValues(alpha: circleAlpha),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: LucideIcon(
                        'message-square-quote',
                        size: 16,
                        color: _triggered
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_drag, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _BotPressBubble extends StatefulWidget {
  const _BotPressBubble({
    required this.bubbleKey,
    required this.color,
    required this.onLongPress,
    required this.child,
  });

  final Key bubbleKey;
  final Color color;
  final VoidCallback onLongPress;
  final Widget child;

  @override
  State<_BotPressBubble> createState() => _BotPressBubbleState();
}

class _BotPressBubbleState extends State<_BotPressBubble> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onLongPressStart: (_) => setState(() => _pressed = true),
    onLongPressEnd: (_) => setState(() => _pressed = false),
    onLongPressCancel: () => setState(() => _pressed = false),
    onLongPress: () {
      if (_pressed) setState(() => _pressed = false);
      widget.onLongPress();
    },
    child: AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 110),
      child: AnimatedOpacity(
        opacity: _pressed ? 0.78 : 1.0,
        duration: const Duration(milliseconds: 110),
        child: Container(
          key: widget.bubbleKey,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: widget.color,
            borderRadius: BorderRadius.circular(8),
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

class _BubbleTail extends CustomPainter {
  const _BubbleTail(this.color, this.right);
  final Color color;
  final bool right;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(right ? 0 : size.width, 0)
      ..lineTo(right ? size.width : 0, size.height / 2)
      ..lineTo(right ? 0 : size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BubbleTail oldDelegate) =>
      color != oldDelegate.color || right != oldDelegate.right;
}
