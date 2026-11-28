import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:gpt_markdown/custom_widgets/markdown_config.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../config/gist_chatbot_config.dart';
import '../state/chat_message.dart';
import '../web_uri.dart';
import 'citation_presentation.dart';
import 'external_link.dart';
import 'loading_shimmer.dart';
import 'pressable.dart';
import 'research_steps.dart';

/// 답변 본문에 쓰는 인라인 문법.
///
/// 서버가 `[cite:N]`을 마크다운 링크로 바꾸므로 `[3]` 같은 번호 표지를 다시 해석하지 않는다.
/// `<u>` 같은 raw HTML도 그리지 않고 글자로 남긴다.
/// 기본 링크 문법은 `[3] … [공지](url)`처럼 앞선 대괄호가 있으면 뒤의 실제 링크까지
/// 한 덩어리로 잡아 본문을 지운다. 링크만 맞는 문법으로 바꿔 넣는다.
final List<MarkdownComponent> _answerInlineComponents = [
  _SafeLinkMd(),
  for (final component in MarkdownComponent.inlineComponents)
    if (component is! SourceTag &&
        component is! UnderLineMd &&
        component is! ATagMd)
      component,
];

/// `[문구](url)`만 링크로 본다. 문구 안의 `]`나 주소 안의 공백은 링크가 아니며,
/// URL 내부의 균형 잡힌 괄호(`(...)`)와 이스케이프된 괄호(`\(`·`\)`)는 보존한다.
class _SafeLinkMd extends InlineMd {
  static const _urlPart =
      r'(?:\\[()]|[^\s()]|\((?:\\[()]|[^\s()]|\((?:\\[()]|[^\s()])*\))*\))+';
  static final _pattern = RegExp('(?<!\\!)\\[[^\\]\\[\\n]+\\]\\($_urlPart\\)');
  static final _parts = RegExp('^\\[([^\\]\\[\\n]+)\\]\\(($_urlPart)\\)\$');
  static final _escapedParen = RegExp(r'\\([()])');

  @override
  RegExp get exp => _pattern;

  @override
  InlineSpan span(BuildContext context, String text, GptMarkdownConfig config) {
    final match = _parts.firstMatch(text);
    if (match == null) return TextSpan(text: text, style: config.style);

    final linkText = match.group(1)!;
    final url = match.group(2)!.replaceAllMapped(_escapedParen, (m) => m[1]!);

    if (config.linkBuilder != null) {
      // linkBuilder가 최종 색상·밑줄(일반 링크 vs 조용한 인용 링크)을 결정하므로
      // 내부 TextSpan에는 색·밑줄을 고정하지 않고 바깥 Text.rich 스타일을 상속하게 둔다.
      final span = TextSpan(
        children: MarkdownComponent.generate(
          context,
          linkText,
          config.copyWith(style: const TextStyle()),
          false,
        ),
      );
      final child = config.linkBuilder!(
        context,
        span,
        url,
        config.style ?? const TextStyle(),
      );
      return WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: child,
      );
    }

    final theme = GptMarkdownTheme.of(context);
    final linkStyle = (config.style ?? const TextStyle()).copyWith(
      color: theme.linkColor,
      decoration: TextDecoration.underline,
      decorationColor: theme.linkColor,
    );
    final span = TextSpan(
      children: MarkdownComponent.generate(
        context,
        linkText,
        config.copyWith(style: linkStyle),
        false,
      ),
      style: linkStyle,
    );
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Text.rich(span),
    );
  }
}

/// 메시지 말풍선 (웹 위젯과 동일: user는 primary 10%/25%, assistant는 흰 배경+테두리)
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.colors,
    this.isLoadingPlaceholder = false,
    this.loadingMessage = '',
  });

  final ChatMessage message;
  final GistChatbotColors colors;

  /// 스트리밍 텍스트가 아직 없을 때 로딩 문구를 표시.
  /// 조사 단계가 있으면 [loadingMessage] 대신 단계 목록을 보여 준다.
  final bool isLoadingPlaceholder;
  final String loadingMessage;

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == MessageRole.user;
    final waitingForText = message.text.isEmpty && isLoadingPlaceholder;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.80,
        ),
        decoration: BoxDecoration(
          color: isUser
              ? colors.userMessageBg.withValues(alpha: 0.10)
              : colors.assistantMessageBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isUser
                ? colors.userMessageBg.withValues(alpha: 0.25)
                : colors.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isUser) ...[
              if (message.images.isNotEmpty)
                _UserImages(images: message.images, colors: colors),
              if (message.images.isNotEmpty && message.text.isNotEmpty)
                const SizedBox(height: 6),
              if (message.text.isNotEmpty || message.images.isEmpty)
                Text(
                  message.text,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
            ] else ...[
              // 조사 단계: 본문 전에는 펼쳐서, 본문이 오면 한 줄 요약으로
              if (message.steps.isNotEmpty)
                ResearchSteps(
                  // 같은 자리에 다른 답변이 오면(재생성) 펼침 상태를 새로 시작하고,
                  // 답변별 펼침 상태를 PageStorage에 저장하는 키로도 쓴다
                  key: PageStorageKey('research_steps_${message.id}'),
                  steps: message.steps,
                  colors: colors,
                  live: waitingForText,
                )
              else if (waitingForText)
                LoadingIndicatorRow(
                  message: loadingMessage,
                  color: colors.textSecondary,
                ),
              if (!waitingForText &&
                  (message.text.isNotEmpty || message.steps.isEmpty))
                _AssistantMarkdown(
                  text: message.text,
                  sources: message.sources,
                  colors: colors,
                ),
            ],
            if (message.sources.isNotEmpty)
              _SourcesSection(sources: message.sources, colors: colors),
          ],
        ),
      ),
    );
  }
}

class _AssistantMarkdown extends StatelessWidget {
  const _AssistantMarkdown({
    required this.text,
    required this.sources,
    required this.colors,
  });

  final String text;
  final List<ChatSource> sources;
  final GistChatbotColors colors;

  @override
  Widget build(BuildContext context) {
    final prepared = prepareAnswerCitations(text, sources);
    final inlineComponents = <MarkdownComponent>[
      if (prepared.badges.isNotEmpty)
        _CitationChipMd(badges: prepared.badges, colors: colors),
      ..._answerInlineComponents,
    ];

    // 헤딩 위계: 웹 위젯(Streamdown)과 동일
    // h1 text-3xl ~ h6 text-sm, 모두 font-semibold
    TextStyle heading(double size) => TextStyle(
      color: colors.text,
      fontSize: size,
      fontWeight: FontWeight.w600,
      height: 1.3,
    );
    return GptMarkdownTheme(
      gptThemeData: GptMarkdownThemeData(
        brightness: Brightness.light,
        h1: heading(30),
        h2: heading(24),
        h3: heading(20),
        h4: heading(18),
        h5: heading(16),
        h6: heading(14),
        linkColor: colors.primary,
        linkHoverColor: colors.primary,
        hrLineColor: colors.border,
        autoAddDividerLineAfterH1: false,
      ),
      child: DefaultTextStyle(
        style: TextStyle(color: colors.text, fontSize: 14, height: 1.4),
        child: GptMarkdown(
          prepared.markdown,
          // 출처 메타데이터가 뒤늦게 도착하면 본문이 같아도 인용 분류를 다시 계산한다
          key: ValueKey(prepared.citationKey),
          style: TextStyle(color: colors.text, fontSize: 14, height: 1.4),
          inlineComponents: inlineComponents,
          // 본문 이미지는 http(s)만 불러온다. 다른 스킴은 요청 자체를 만들지 않는다.
          imageBuilder: (context, url, width, height) {
            final uri = Uri.tryParse(url.trim());
            if (uri == null || !isWebUri(uri)) return const SizedBox.shrink();
            return Image.network(
              url,
              width: width,
              height: height,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stack) => const SizedBox.shrink(),
            );
          },
          linkBuilder: (context, span, url, style) {
            // javascript: 같은 주소는 링크처럼 보이지 않게 하고 열지 않는다.
            if (safeExternalUri(url) == null) {
              return Text.rich(
                TextSpan(text: span.toPlainText(), style: style),
              );
            }
            final link = parseExternalLinkInfo(url);
            final isQuietCitation =
                link != null &&
                (link.isZiggleNotice ||
                    citationSourceFor(url, sources) != null);
            final linkColor = isQuietCitation ? colors.text : colors.primary;
            final underlineColor = isQuietCitation
                ? colors.text.withValues(alpha: 0.25)
                : colors.primary;
            return GestureDetector(
              onTap: () => openExternalLink(url),
              child: Text.rich(
                span,
                style: style.copyWith(
                  color: linkColor,
                  decoration: TextDecoration.underline,
                  decorationColor: underlineColor,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 치환된 인라인 인용 토큰(`\uE000CITE:N\uE001`)을 웹 위젯과 같은 둥근 배지로 렌더링한다.
class _CitationChipMd extends InlineMd {
  _CitationChipMd({required this.badges, required this.colors});

  final List<CitationBadgeData> badges;
  final GistChatbotColors colors;

  @override
  RegExp get exp => citationBadgeTokenPattern;

  @override
  InlineSpan span(BuildContext context, String text, GptMarkdownConfig config) {
    final match = citationBadgeTokenPattern.firstMatch(text);
    final index = match == null ? null : int.tryParse(match.group(1)!);
    if (index == null || index < 0 || index >= badges.length) {
      return const TextSpan();
    }
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: _CitationChip(badge: badges[index], colors: colors),
    );
  }
}

/// 본문 내 인라인 출처 배지 (Ziggle 심볼 또는 사이트 파비콘 + 짧은 라벨)
class _CitationChip extends StatelessWidget {
  const _CitationChip({required this.badge, required this.colors});

  final CitationBadgeData badge;
  final GistChatbotColors colors;

  @override
  Widget build(BuildContext context) {
    final chipBg = Color.alphaBlend(
      colors.textSecondary.withValues(alpha: 0.10),
      colors.assistantMessageBg,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        container: true,
        link: true,
        label: '${badge.title} — ${badge.label} 출처',
        excludeSemantics: true,
        onTap: () => openExternalLink(badge.url),
        child: Tooltip(
          message: badge.title,
          excludeFromSemantics: true,
          decoration: BoxDecoration(
            color: colors.assistantMessageBg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: colors.border),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          textStyle: TextStyle(fontSize: 11, height: 1.35, color: colors.text),
          child: Pressable(
            onTap: () => openExternalLink(badge.url),
            pressedScale: 0.95,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 180),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: chipBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SourceBrandMark(link: badge.link, colors: colors, size: 13),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      badge.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceBrandMark extends StatelessWidget {
  const _SourceBrandMark({
    required this.link,
    required this.colors,
    required this.size,
  });

  final ExternalLinkInfo link;
  final GistChatbotColors colors;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (link.isZiggleNotice) {
      return SvgPicture.asset(
        'packages/gist_chatbot_flutter/assets/images/ziggle_symbol.svg',
        width: size,
        height: size,
      );
    }
    return Image.network(
      link.faviconUrl,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) =>
          Icon(Icons.public, size: size - 1, color: colors.textSecondary),
    );
  }
}

/// 출처 영역: 상단 구분선 + 배지 + 이미지.
/// 배지는 서버가 준 순서(내부 문서 → 공지 → 웹)를 그대로 따른다.
class _SourcesSection extends StatelessWidget {
  const _SourcesSection({required this.sources, required this.colors});

  final List<ChatSource> sources;
  final GistChatbotColors colors;

  @override
  Widget build(BuildContext context) {
    final images = sources.where((s) => s.isImage).toList();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final source in sources.where((s) => !s.isImage))
                _SourceBadge(source: source, colors: colors),
            ],
          ),
          for (final source in images)
            _SourceImage(source: source, colors: colors),
        ],
      ),
    );
  }
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.source, required this.colors});

  final ChatSource source;
  final GistChatbotColors colors;

  /// 출처 종류를 아이콘과 스크린리더 문구로 구분한다 (내부 문서 / Ziggle 공지 / 웹)
  (IconData, String) get _kind => switch (source.kind) {
    ChatSourceKind.document => (Icons.description_outlined, '참고 문서'),
    ChatSourceKind.notice => (Icons.campaign_outlined, 'Ziggle 공지'),
    ChatSourceKind.web => (
      Icons.public,
      source.official ? '학교 공식 웹 출처' : '외부 웹 출처',
    ),
  };

  /// 학교 공식 도메인이 아닌 웹 출처. 공식이어도 내용의 정확성을 보증하지는 않으므로
  /// 공식 쪽을 강조하지 않고 외부 쪽에만 표시를 붙인다.
  bool get _isExternalWeb =>
      source.kind == ChatSourceKind.web && !source.official;

  String get _title {
    final title = source.title ?? Uri.tryParse(source.url)?.host ?? source.url;
    // 웹 출처 제목은 보통 호스트명이라 www.는 떼고 보여 준다
    return source.kind == ChatSourceKind.web
        ? title.replaceFirst(RegExp(r'^www\.'), '')
        : title;
  }

  @override
  Widget build(BuildContext context) {
    final (icon, kindLabel) = _kind;
    return Semantics(
      link: true,
      label: '$kindLabel: $_title',
      excludeSemantics: true,
      // 하위 Pressable의 tap 액션이 제외되므로 스크린리더 활성화를 여기서 연결한다
      onTap: () => openExternalLink(source.url),
      child: _buildBadge(icon),
    );
  }

  Widget _buildBadge(IconData icon) {
    final link = source.kind == ChatSourceKind.notice
        ? parseExternalLinkInfo(source.url)
        : null;
    final leading = link != null && link.isZiggleNotice
        ? SvgPicture.asset(
            'packages/gist_chatbot_flutter/assets/images/ziggle_symbol.svg',
            width: 13,
            height: 13,
          )
        : Icon(icon, size: 12, color: colors.text);

    return Pressable(
      onTap: () => openExternalLink(source.url),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            leading,
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                _title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
            if (_isExternalWeb) ...[
              const SizedBox(width: 6),
              Text(
                '외부',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 10,
                  height: 1.2,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ],
            const SizedBox(width: 6),
            Icon(Icons.open_in_new, size: 12, color: colors.text),
          ],
        ),
      ),
    );
  }
}

/// 이미지 출처 (16:9 스켈레톤 → 이미지, 탭 시 외부 브라우저)
class _SourceImage extends StatelessWidget {
  const _SourceImage({required this.source, required this.colors});

  final ChatSource source;
  final GistChatbotColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: GestureDetector(
        onTap: () => openExternalLink(source.url),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            source.url,
            width: double.infinity,
            fit: BoxFit.fitWidth,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return AspectRatio(
                aspectRatio: 16 / 9,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.border.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.border),
                  ),
                ),
              );
            },
            errorBuilder: (context, error, stack) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// 사용자 메시지에 첨부된 이미지 썸네일 (탭하면 블러 오버레이로 크게 보기)
class _UserImages extends StatelessWidget {
  const _UserImages({required this.images, required this.colors});

  final List<ChatImageAttachment> images;
  final GistChatbotColors colors;

  @override
  Widget build(BuildContext context) {
    if (images.length == 1) {
      final image = images.single;
      return _buildTile(
        context,
        image,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220, maxHeight: 220),
          child: Image.memory(
            image.bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _brokenPlaceholder(80),
          ),
        ),
      );
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final image in images)
          _buildTile(
            context,
            image,
            child: SizedBox(
              width: 76,
              height: 76,
              child: Image.memory(
                image.bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _brokenPlaceholder(76),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTile(
    BuildContext context,
    ChatImageAttachment image, {
    required Widget child,
  }) {
    return Semantics(
      button: true,
      label: '첨부 이미지 크게 보기',
      child: Pressable(
        onTap: () => _openImageOverlay(context, image),
        pressedScale: 0.97,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _brokenPlaceholder(double size) => SizedBox(
    width: size,
    height: size,
    child: ColoredBox(
      color: colors.border.withValues(alpha: 0.35),
      child: Icon(Icons.image_outlined, size: 22, color: colors.textSecondary),
    ),
  );

  void _openImageOverlay(BuildContext context, ChatImageAttachment image) {
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        transitionDuration: const Duration(milliseconds: 160),
        reverseTransitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (context, animation, _) =>
            _ImagePreviewOverlay(image: image, animation: animation),
      ),
    );
  }
}

/// 첨부 이미지 확대 오버레이 (ChatPanel과 같은 dim+blur 커스텀 전환)
class _ImagePreviewOverlay extends StatelessWidget {
  const _ImagePreviewOverlay({required this.image, required this.animation});

  final ChatImageAttachment image;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOut);
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: AnimatedBuilder(
                animation: curved,
                builder: (context, _) {
                  final v = curved.value;
                  return BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 6 * v, sigmaY: 6 * v),
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.65 * v),
                    ),
                  );
                },
              ),
            ),
          ),
          FadeTransition(
            opacity: curved,
            child: SafeArea(
              child: Stack(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: InteractiveViewer(
                        minScale: 1,
                        maxScale: 4,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.memory(
                            image.bytes,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Tooltip(
                      message: '닫기',
                      child: Pressable(
                        onTap: () => Navigator.of(context).pop(),
                        pressedScale: 0.90,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            color: Color(0x990F172A),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
