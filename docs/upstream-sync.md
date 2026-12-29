# 协议同步与来源

本仓库基于 [YCode](https://github.com/shuishani/ycode) 开发，并同步跟进 [BaoCode](https://github.com/baocode-dev/baocode) 桌面端的协议与部分渲染实现。界面与交互为个人定制版本，不代表上游官方行为。

## 协议

- `vendor/bao_link`、`vendor/bao_iroh` 基于 BaoCode 官方提交 `4ba7d951` 的 `packages/` 目录，Dart 与 Rust 绑定成对同步；已额外同步 BaoCode 桌面端 `v2.0.8`（`1c3b06dc`）的分片文件传输协议（`LinkPieces`、`fetch`、`callWithPieces`、`uploadPieces`、`download` 的 `pieces` 参数及 1 MiB `LinkLimits.piece`），以及以下第一批稳定性修补：
  - `d102c2f2`：移除已下线的 `relay-us1` / `relay-jp1` 内置中继，新增 `retiredLinkRelays` / `filterActiveRelays`，并在 `IrohLinkNode` 转发原生日志。
  - `d4d3171c`：`vendor/bao_iroh/rust` 切换 `baocode-dev/iroh` 补丁提交 `6be1cc2dd10f14c1545b2aa8a973fdd7946c6715` 并关闭 `captive_portal_check`，消除单中继 3 秒启动延迟。
  - `e44fb320`：Android 端新增 `vendor/bao_iroh/rust/src/dns.rs` 使用系统 `getaddrinfo` 解析域名（1 秒超时回退公共 DNS）。
  - `99d62f31`：新增 `LinkEvents.ack`，收到带 `seq` 的会话更新时立即回确认，配合电脑端流控合并。
  - `cec02c26`：`LinkPieces` 增加向后兼容的可选 `offset` / `totalSize` 字段以支持断点续传。
  - `1b10c8e0`：`lib/chat/message_view_bot.dart` 的 `_BotAgentCard` 兼容 `SessionSummary.alias` 匹配与跳转。
  - 第二批协议扩展：`fd4da35e` / `8a0aeb60`（排队消息 `queued` 及 `cancelQueued` / `sendQueuedNow` / `moveQueued` / `setQueuedHeld`）、`75b594ef`（`LinkTask.stoppable`）、`81a874a0`（`polishPrompt` / `cancelPolishPrompt`）。
- 保留本地可选方法 `quota`（额度查询），声明在 `vendor/bao_link/lib/src/protocol.dart`。官方电脑端不支持时，手机端显示「此电脑不支持额度查询」，不影响其他功能。
- `vendor/bao_link/lib/src/peer.dart` 保留本地连接恢复修补：请求写失败及时返回，独立流写失败复位该流，无等待方的控制消息写失败结束连接；独立流超时包含开流等待，迟到的流不再发送请求。回前台 `state` 探测使用独立请求流；256 KiB 及以上消息在工作 isolate 解析，控制流按原顺序应用结果。
- 同步 `vendor/` 时只比对差异并选择性合入，保留 `quota` 与上述修补，不整目录覆盖。

## 兼容约定

- 只用 link v2：iroh/QUIC、Ed25519、ALPN `baocode/link/2`。旧的 X25519 配对记录保留并标为「需要重新配对」，不自动信任，也不自动拨号。
- 中继以电脑公布的策略为准：direct 电脑不碰任何中继；配对时在 hello 之前只走局域网地址。
- 断线不重放写请求；增量补丁对不上基线时重新打开订阅。

## 来自 BaoCode 的文件

以下文件从 BaoCode 电脑端（官方提交 `cff287f1`）复制或改编，适配了手机的主题和交互，适用 GPL-3.0-only，版权归 BaoCode 作者。修改它们之前，先对照电脑端的同名文件。

- `lib/chat/`：`chat_models.dart`、`chat_output.dart`、`step_folds.dart`
- `lib/chat/markdown/`：`code_citation.dart`、`file_link.dart`、`finite_selection_edges.dart`、`hover_builder.dart`、`hover_scrollbar.dart`、`inline_code.dart`、`lazy_segment.dart`、`markdown_cjk.dart`、`markdown_math.dart`、`markdown_tags.dart`、`markdown_view.dart`、`mermaid_code_block.dart`、`safe_selection_indexes.dart`、`will_change_paint.dart`
- `lib/chat/widgets/`：`activity_row.dart`、`agent_step.dart`、`assistant_text.dart`、`chat_item_view.dart`、`command_step.dart`、`edge_fade_mask.dart`、`edit_step.dart`、`fade_curve.dart`、`flip_switcher.dart`、`fold_line.dart`、`live_selectable_text.dart`、`notice_row.dart`、`pixel_loader.dart`、`plan_card.dart`、`rolling_text.dart`、`shell_highlight.dart`、`shimmer_text.dart`、`step_clock.dart`、`step_header.dart`、`step_images.dart`、`strings.dart`、`terminal_text.dart`、`thinking_section.dart`、`thinking_spark.dart`、`tool_call_row.dart`、`turn_footer.dart`
- 其他：`lib/link/chat_codec.dart`、`lib/theme/material_file_icons.dart`、`lib/ui/tasks/chat_page.dart`、`lib/ui/widgets/model_icon.dart`

图标等素材的来源见 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。
