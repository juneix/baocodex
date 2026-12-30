import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../chat/markdown/markdown_view.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/lucide_icon.dart';
import 'file_source_view.dart';

/// 接收其他应用分享或打开的本地文件，离线复用现有 Markdown 与代码高亮预览。
class LocalFilePreviewPage extends StatefulWidget {
  const LocalFilePreviewPage({
    super.key,
    required this.state,
    required this.name,
    required this.text,
  });

  final AppState state;
  final String name;
  final String text;

  @override
  State<LocalFilePreviewPage> createState() => _LocalFilePreviewPageState();
}

class _LocalFilePreviewPageState extends State<LocalFilePreviewPage> {
  late bool _preview;
  bool _wrap = true;

  bool get _isMarkdown => RegExp(
    r'\.(md|markdown|mdown|mkd)$',
    caseSensitive: false,
  ).hasMatch(widget.name);

  @override
  void initState() {
    super.initState();
    _preview = _isMarkdown;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_isMarkdown)
            IconButton(
              tooltip: _preview
                  ? state.tr('查看源码', 'View source')
                  : state.tr('预览', 'Preview'),
              icon: LucideIcon(_preview ? 'code' : 'eye', size: 20),
              onPressed: () => setState(() => _preview = !_preview),
            ),
          if (!_preview)
            IconButton(
              tooltip: state.tr('自动换行', 'Word wrap'),
              icon: LucideIcon(
                'wrap-text',
                size: 20,
                color: _wrap ? theme.colorScheme.primary : null,
              ),
              onPressed: () => setState(() => _wrap = !_wrap),
            ),
          IconButton(
            tooltip: state.tr('复制内容', 'Copy contents'),
            icon: const LucideIcon('copy', size: 20),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: widget.text));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(state.tr('已复制', 'Copied'))),
                );
              }
            },
          ),
        ],
      ),
      body: _preview
          ? Builder(
              builder: (context) {
                final segments = markdownSegmentNodes(widget.text);
                return SelectionArea(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    itemCount: segments.length,
                    itemBuilder: (context, index) => Padding(
                      padding: index == 0
                          ? EdgeInsets.zero
                          : EdgeInsets.only(top: MobileTheme.markdownGap),
                      child: MarkdownBlocks(
                        nodes: segments[index],
                        style: MobileTheme.messageStyleOf(context),
                        options: MarkdownOptions(
                          colors: theme.colorScheme,
                          headingSizes: MobileTheme.headingSizesOf(context),
                          gap: MobileTheme.markdownGap,
                          inlineCodeStyle: MobileTheme.codeStyleOf(context),
                        ),
                      ),
                    ),
                  ),
                );
              },
            )
          : FileSourceView(
              text: widget.text,
              path: widget.name,
              wrap: _wrap,
            ),
    );
  }
}
