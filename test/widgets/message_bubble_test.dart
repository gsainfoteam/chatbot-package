import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gist_chatbot_flutter/src/config/gist_chatbot_config.dart';
import 'package:gist_chatbot_flutter/src/state/chat_message.dart';
import 'package:gist_chatbot_flutter/src/widgets/message_bubble.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

void main() {
  group('MessageBubble', () {
    const colors = GistChatbotColors();

    testWidgets('renders user message as plain text', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: '1',
                role: MessageRole.user,
                text: 'Hello',
              ),
              colors: colors,
            ),
          ),
        ),
      );

      expect(find.text('Hello'), findsOneWidget);
      expect(find.byType(GptMarkdown), findsNothing);
    });

    testWidgets('renders assistant message with markdown', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: '2',
                role: MessageRole.assistant,
                text: 'Hi there',
              ),
              colors: colors,
            ),
          ),
        ),
      );

      expect(find.byType(GptMarkdown), findsOneWidget);
    });

    testWidgets(
      'keeps citation markers and raw HTML as text, and drops unsafe images',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  id: 'md',
                  role: MessageRole.assistant,
                  text: '조항 [3]과 [cite:1]은 그대로입니다. <u>밑줄</u>',
                ),
                colors: colors,
              ),
            ),
          ),
        );

        final plain = tester
            .widgetList<RichText>(find.byType(RichText))
            .map((richText) => richText.text.toPlainText())
            .join('\n');
        expect(plain, contains('[3]'));
        expect(plain, contains('[cite:1]'));
        expect(plain, contains('<u>밑줄</u>'));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  id: 'img',
                  role: MessageRole.assistant,
                  text: '그림 ![x](javascript:alert(1)) 끝',
                ),
                colors: colors,
              ),
            ),
          ),
        );
        expect(find.byType(Image), findsNothing);
        expect(find.textContaining('그림'), findsWidgets);
        expect(find.textContaining('끝'), findsWidgets);
      },
    );

    testWidgets('underlines http(s) links and leaves other schemes as text', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 'link',
                role: MessageRole.assistant,
                text:
                    '규정 [3]은 [안내](https://example.com/guide)와 '
                    '[스크립트](javascript:alert(1))',
              ),
              colors: colors,
            ),
          ),
        ),
      );

      bool hasUnderline(InlineSpan span, String text, [TextStyle? inherited]) {
        if (span is! TextSpan) return false;
        final style = inherited?.merge(span.style) ?? span.style;
        if ((span.text ?? '').contains(text) &&
            style?.decoration == TextDecoration.underline) {
          return true;
        }
        return (span.children ?? const <InlineSpan>[]).any(
          (child) => hasUnderline(child, text, style),
        );
      }

      final rendered = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((richText) => richText.text)
          .toList();
      final plain = rendered.map((span) => span.toPlainText()).join('\n');
      // 앞에 번호 표지가 있어도 뒤의 실제 링크는 남는다
      expect(plain, contains('[3]'));
      expect(rendered.any((span) => hasUnderline(span, '안내')), isTrue);
      expect(rendered.any((span) => hasUnderline(span, '스크립트')), isFalse);
      expect(plain, contains('스크립트'));
    });

    testWidgets(
      'renders Ziggle citations once as a compact pill badge and hides repeats',
      (tester) async {
        const noticeUrl = 'https://ziggle.gistory.me/notice/42';
        const noticeTitle = '인문사회과학부 런치톡 안내';
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  id: 'cite',
                  role: MessageRole.assistant,
                  text:
                      '행사 공지입니다 [$noticeTitle]($noticeUrl)\n'
                      '- 행사명: 런치 톡 [$noticeTitle]($noticeUrl)\n'
                      '- 대상: 학생 누구나 [$noticeTitle]($noticeUrl)',
                  sources: [
                    ChatSource(
                      type: 'url',
                      url: noticeUrl,
                      title: noticeTitle,
                      kind: ChatSourceKind.notice,
                    ),
                  ],
                ),
                colors: colors,
              ),
            ),
          ),
        );

        // 본문 인라인 배지는 1개만 표시된다
        expect(find.text('Ziggle'), findsOneWidget);
        expect(
          find.bySemanticsLabel('$noticeTitle — Ziggle 출처'),
          findsOneWidget,
        );
        // 본문에서 반복된 긴 공지 제목 링크는 제거되고 하단 출처 목록에만 1회 남는다
        expect(find.textContaining(noticeTitle), findsOneWidget);
      },
    );

    testWidgets('reclassifies inline web citation when sources arrive late', (
      tester,
    ) async {
      const webUrl = 'https://www.gist.ac.kr/kr/notice';
      const answer = '학사 안내를 확인하세요 [학사 안내]($webUrl)';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 'late',
                role: MessageRole.assistant,
                text: answer,
              ),
              colors: colors,
            ),
          ),
        ),
      );

      expect(find.bySemanticsLabel('학사 안내 — gist.ac.kr 출처'), findsNothing);

      // 스트림 종료 후 sources 메타데이터가 뒤늦게 채워지면 배지로 갱신된다
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 'late',
                role: MessageRole.assistant,
                text: answer,
                sources: [
                  ChatSource(
                    type: 'url',
                    url: webUrl,
                    title: '학사 안내',
                    kind: ChatSourceKind.web,
                  ),
                ],
              ),
              colors: colors,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.bySemanticsLabel('학사 안내 — gist.ac.kr 출처'), findsOneWidget);
    });

    testWidgets(
      'preserves balanced-paren URLs and applies quiet citation color to inner spans',
      (tester) async {
        const noticeUrl = 'https://ziggle.gistory.me/notice/42';
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  id: 'quiet-and-paren',
                  role: MessageRole.assistant,
                  text:
                      '참고 [문서](https://example.com/Function_(mathematics)) 및 '
                      '[첫 공지]($noticeUrl)와 [공지 원문]($noticeUrl)',
                ),
                colors: colors,
              ),
            ),
          ),
        );

        Color? colorFor(
          InlineSpan span,
          String target, [
          TextStyle? inherited,
        ]) {
          if (span is! TextSpan) return null;
          final style = inherited?.merge(span.style) ?? span.style;
          if ((span.text ?? '').contains(target)) {
            return style?.color;
          }
          for (final child in span.children ?? const <InlineSpan>[]) {
            final found = colorFor(child, target, style);
            if (found != null) return found;
          }
          return null;
        }

        final rendered = tester
            .widgetList<RichText>(find.byType(RichText))
            .map((r) => r.text)
            .toList();
        final plain = rendered.map((s) => s.toPlainText()).join('\n');

        // URL 끝 괄호가 본문에 남지 않는다
        expect(plain, isNot(contains(')')));
        // 일반 링크는 강조색(primary), 반복 출처 링크는 조용한 본문색(text)을 쓴다
        expect(
          rendered.map((s) => colorFor(s, '문서')).whereType<Color>().single,
          colors.primary,
        );
        expect(
          rendered.map((s) => colorFor(s, '공지 원문')).whereType<Color>().single,
          colors.text,
        );
      },
    );

    testWidgets(
      'updates inline badge when Ziggle target URL changes with empty sources',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  id: 'swap',
                  role: MessageRole.assistant,
                  text: '안내 [첫 공지](https://ziggle.gistory.me/notice/1)',
                ),
                colors: colors,
              ),
            ),
          ),
        );
        expect(find.bySemanticsLabel('첫 공지 — Ziggle 출처'), findsOneWidget);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  id: 'swap',
                  role: MessageRole.assistant,
                  text: '안내 [둘째 공지](https://ziggle.gistory.me/notice/2)',
                ),
                colors: colors,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.bySemanticsLabel('둘째 공지 — Ziggle 출처'), findsOneWidget);
        expect(find.bySemanticsLabel('첫 공지 — Ziggle 출처'), findsNothing);
      },
    );

    testWidgets('shows loading indicator while streaming placeholder', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: '3',
                role: MessageRole.assistant,
                text: '',
              ),
              colors: colors,
              isLoadingPlaceholder: true,
              loadingMessage: '답변을 준비하고 있어요',
            ),
          ),
        ),
      );

      expect(find.text('답변을 준비하고 있어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('MessageBubble research steps', () {
    const colors = GistChatbotColors();

    ResearchStep step(
      String id,
      String label,
      ResearchStepStatus status, {
      String kind = 'search_notices',
      String? thought,
      int? resultCount,
    }) => ResearchStep(
      id: id,
      kind: kind,
      label: label,
      status: status,
      thought: thought,
      resultCount: resultCount,
    );

    Future<void> pumpBubble(
      WidgetTester tester, {
      required List<ResearchStep> steps,
      String text = '',
      bool loading = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            message: ChatMessage(
              id: 'a',
              role: MessageRole.assistant,
              text: text,
              steps: steps,
            ),
            colors: colors,
            isLoadingPlaceholder: loading,
            loadingMessage: '답변을 준비하고 있어요',
          ),
        ),
      ),
    );

    testWidgets('shows live steps instead of the default loading phrase', (
      tester,
    ) async {
      await pumpBubble(
        tester,
        loading: true,
        steps: [
          step(
            'research',
            '자료를 더 찾아보고 있어요',
            ResearchStepStatus.running,
            kind: 'research',
          ),
          step(
            'call_1',
            'Ziggle 공지를 찾고 있어요',
            ResearchStepStatus.running,
            thought: '신청 기간을 확인할게요.',
          ),
        ],
      );

      expect(find.text('답변을 준비하고 있어요'), findsNothing);
      expect(find.text('관련 공지를 찾고 있어요'), findsOneWidget);
      expect(find.text('자료를 더 찾아보고 있어요'), findsNothing);
      expect(find.text('Ziggle 공지를 찾고 있어요'), findsOneWidget);
      // 보조 문구는 끝 마침표를 떼고 보여 준다
      expect(find.text('신청 기간을 확인할게요'), findsOneWidget);
      expect(find.byType(GptMarkdown), findsNothing);
    });

    testWidgets('says the answer is being written once research is done', (
      tester,
    ) async {
      await pumpBubble(
        tester,
        loading: true,
        steps: [
          step(
            'research',
            '자료 3개를 모았어요',
            ResearchStepStatus.done,
            kind: 'research',
          ),
          step('call_1', 'Ziggle 공지 3개를 불러왔어요', ResearchStepStatus.done),
        ],
      );

      expect(find.text('답변을 정리하고 있어요'), findsOneWidget);
      expect(find.text('Ziggle 공지 3개를 불러왔어요'), findsOneWidget);
    });

    testWidgets('collapses to a summary that expands on tap', (tester) async {
      await pumpBubble(
        tester,
        text: '답변입니다',
        steps: [
          step(
            'research',
            '자료 3개를 모았어요',
            ResearchStepStatus.done,
            kind: 'research',
            resultCount: 3,
          ),
          step('call_1', 'Ziggle 공지 3개를 불러왔어요', ResearchStepStatus.done),
        ],
      );

      expect(find.byType(GptMarkdown), findsOneWidget);
      expect(find.text('자료 3개를 모았어요'), findsOneWidget);
      expect(find.text('Ziggle 공지 3개를 불러왔어요'), findsNothing);

      await tester.tap(find.text('자료 3개를 모았어요'));
      await tester.pumpAndSettle();
      expect(find.text('Ziggle 공지 3개를 불러왔어요'), findsOneWidget);

      await tester.tap(find.text('자료 3개를 모았어요'));
      await tester.pumpAndSettle();
      expect(find.text('Ziggle 공지 3개를 불러왔어요'), findsNothing);
    });

    testWidgets('a stop or incomplete notice renders as italics, not markers', (
      tester,
    ) async {
      // 상위 span의 스타일을 물려받은 결과로 기울임 여부를 본다
      bool hasItalic(InlineSpan span, String text, [TextStyle? inherited]) {
        if (span is! TextSpan) return false;
        final style = inherited?.merge(span.style) ?? span.style;
        if ((span.text ?? '').contains(text) &&
            style?.fontStyle == FontStyle.italic) {
          return true;
        }
        return (span.children ?? const <InlineSpan>[]).any(
          (child) => hasItalic(child, text, style),
        );
      }

      // 컨트롤러가 본문 뒤에 붙이는 형식 그대로
      for (final notice in ['응답이 중지되었어요', '응답이 끝까지 전달되지 않았습니다']) {
        await pumpBubble(
          tester,
          steps: const [],
          text: '- **신청 기간**: 공지 참고\n\n*($notice)*',
        );

        final rendered = tester
            .widgetList<RichText>(find.byType(RichText))
            .map((r) => r.text)
            .toList();
        // 기울임 표지(*, _)가 글자로 남지 않는다
        expect(
          rendered.map((span) => span.toPlainText()).join('\n'),
          isNot(anyOf(contains('*'), contains('_'))),
        );
        expect(
          rendered.any((span) => hasItalic(span, notice)),
          isTrue,
          reason: '"$notice" 안내가 기울임으로 보여야 한다',
        );
      }
    });

    testWidgets('summarises stopped and failed research in its own words', (
      tester,
    ) async {
      // 서버 label은 진행 중 문구 그대로 남으므로 그대로 쓰지 않는다
      await pumpBubble(
        tester,
        text: '응답이 중지되었어요.',
        steps: [
          step(
            'research',
            '자료를 더 찾아보고 있어요',
            ResearchStepStatus.stopped,
            kind: 'research',
          ),
        ],
      );
      expect(find.text('자료 찾기를 중단했어요'), findsOneWidget);
      expect(find.text('자료를 더 찾아보고 있어요'), findsNothing);
      expect(find.bySemanticsLabel('중단됨'), findsOneWidget);

      await pumpBubble(
        tester,
        text: '받다 만 답변',
        steps: [
          step(
            'research',
            '자료를 더 찾아보고 있어요',
            ResearchStepStatus.failed,
            kind: 'research',
          ),
        ],
      );
      expect(find.text('자료를 더 찾지 못했어요'), findsOneWidget);
      expect(find.bySemanticsLabel('실패'), findsOneWidget);
    });
  });

  group('MessageBubble sources', () {
    const colors = GistChatbotColors();

    testWidgets('marks each source kind and flags non-official web sources', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 's',
                role: MessageRole.assistant,
                text: '답변',
                sources: [
                  ChatSource(
                    type: 'url',
                    url: 'https://rc.example.com/resource/guide.pdf',
                    title: '학사 안내',
                  ),
                  ChatSource(
                    type: 'url',
                    url: 'https://ziggle.gistory.me/notice/42',
                    title: '장학금 신청 안내',
                    kind: ChatSourceKind.notice,
                  ),
                  ChatSource(
                    type: 'url',
                    url: 'https://www.gist.ac.kr/example',
                    title: 'www.gist.ac.kr',
                    kind: ChatSourceKind.web,
                    official: true,
                  ),
                  ChatSource(
                    type: 'url',
                    url: 'https://blog.example.com/a',
                    title: 'blog.example.com',
                    kind: ChatSourceKind.web,
                  ),
                ],
              ),
              colors: colors,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.description_outlined), findsOneWidget);
      expect(find.byType(SvgPicture), findsOneWidget);
      expect(find.byIcon(Icons.public), findsNWidgets(2));
      expect(find.text('gist.ac.kr'), findsOneWidget);
      // 공식 도메인이 아닌 웹 출처에만 외부 표시
      expect(find.text('외부'), findsOneWidget);

      expect(find.bySemanticsLabel('참고 문서: 학사 안내'), findsOneWidget);
      expect(find.bySemanticsLabel('Ziggle 공지: 장학금 신청 안내'), findsOneWidget);
      expect(find.bySemanticsLabel('학교 공식 웹 출처: gist.ac.kr'), findsOneWidget);
      expect(
        find.bySemanticsLabel('외부 웹 출처: blog.example.com'),
        findsOneWidget,
      );
    });
  });

  group('MessageBubble user images', () {
    const colors = GistChatbotColors();
    final validPng = Uint8List.fromList(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
      ),
    );
    final attachment = ChatImageAttachment(
      id: '550e8400-e29b-41d4-a716-446655440010',
      bytes: validPng,
      mimeType: 'image/png',
      name: 'sample.png',
    );

    testWidgets(
      'renders image-only user bubble and opens fullscreen preview on tap',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                message: ChatMessage(
                  id: 'u-img',
                  role: MessageRole.user,
                  text: '',
                  images: [attachment],
                ),
                colors: colors,
              ),
            ),
          ),
        );

        expect(find.byType(Image), findsOneWidget);
        expect(find.byType(Text), findsNothing);

        await tester.tap(find.bySemanticsLabel('첨부 이미지 크게 보기'));
        await tester.pumpAndSettle();

        expect(find.byType(InteractiveViewer), findsOneWidget);
        await tester.tap(find.byTooltip('닫기'));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsNothing);
      },
    );

    testWidgets('renders multiple thumbnails alongside user text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: ChatMessage(
                id: 'u-multi',
                role: MessageRole.user,
                text: '두 장 비교해줘',
                images: [
                  attachment,
                  ChatImageAttachment(
                    id: '550e8400-e29b-41d4-a716-446655440011',
                    bytes: validPng,
                    mimeType: 'image/png',
                  ),
                ],
              ),
              colors: colors,
            ),
          ),
        ),
      );

      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text('두 장 비교해줘'), findsOneWidget);
    });
  });
}
