import 'package:flutter_test/flutter_test.dart';
import 'package:gist_chatbot_flutter/src/state/chat_message.dart';
import 'package:gist_chatbot_flutter/src/widgets/citation_presentation.dart';

void main() {
  group('parseExternalLinkInfo', () {
    test('detects Ziggle notice links and strips www. from hostnames', () {
      final ziggle = parseExternalLinkInfo(
        'https://ziggle.gistory.me/notice/123?lang=ko',
      );
      expect(ziggle, isNotNull);
      expect(ziggle!.hostname, 'ziggle.gistory.me');
      expect(ziggle.isZiggleNotice, isTrue);
      expect(ziggle.faviconUrl, 'https://ziggle.gistory.me/favicon.ico');

      final ziggleRoot = parseExternalLinkInfo('https://ziggle.gistory.me/');
      expect(ziggleRoot, isNotNull);
      expect(ziggleRoot!.isZiggleNotice, isFalse);

      final web = parseExternalLinkInfo(
        'https://www.gist.ac.kr/kr/html/sub01/0101.html',
      );
      expect(web, isNotNull);
      expect(web!.hostname, 'gist.ac.kr');
      expect(web.isZiggleNotice, isFalse);
      expect(web.faviconUrl, 'https://www.gist.ac.kr/favicon.ico');
    });

    test('rejects non-http(s), malformed, or credentialed URLs', () {
      expect(parseExternalLinkInfo('javascript:alert(1)'), isNull);
      expect(parseExternalLinkInfo('mailto:test@gist.ac.kr'), isNull);
      expect(parseExternalLinkInfo('https://user:pass@gist.ac.kr/a'), isNull);
      expect(parseExternalLinkInfo('not a url'), isNull);
    });
  });

  group('citationSourceFor', () {
    const sources = [
      ChatSource(
        type: 'url',
        url: 'https://www.gist.ac.kr/kr/notice?id=1',
        title: '학사 공지',
        kind: ChatSourceKind.web,
      ),
      ChatSource(
        type: 'url',
        url: 'https://ziggle.gistory.me/notice/42',
        title: '런치톡 안내',
        kind: ChatSourceKind.notice,
      ),
      ChatSource(
        type: 'url',
        url: 'https://rc.example.com/guide.pdf',
        title: '문서 출처',
        kind: ChatSourceKind.document,
      ),
    ];

    test('matches exact normalized notice and web URLs only', () {
      expect(
        citationSourceFor(
          'https://www.gist.ac.kr/kr/notice?id=1',
          sources,
        )?.title,
        '학사 공지',
      );
      expect(
        citationSourceFor('https://www.gist.ac.kr/kr/notice?id=2', sources),
        isNull,
      );
      expect(
        citationSourceFor(
          'https://ziggle.gistory.me/notice/42',
          sources,
        )?.title,
        '런치톡 안내',
      );
      // document 출처는 인라인 배지 매칭에서 제외
      expect(
        citationSourceFor('https://rc.example.com/guide.pdf', sources),
        isNull,
      );
    });
  });

  group('prepareAnswerCitations', () {
    const noticeUrl = 'https://ziggle.gistory.me/notice/42';
    const noticeTitle = "인문사회과학부 런치톡_성큼 들어온 AI, 이제 '어떻게'를 물을 시간(11.26.)";
    const noticeSource = ChatSource(
      type: 'url',
      url: noticeUrl,
      title: noticeTitle,
      kind: ChatSourceKind.notice,
    );

    test(
      'shows one badge per source and hides repeated trailing citations in bullets',
      () {
        const answer =
            '''지글에서 확인해보니, 이건 **인문사회과학부 런치톡 행사 공지**입니다.
[$noticeTitle]($noticeUrl)

## 공지 내용
- **행사명**: 2026학년도 2학기 네 번째 런치 톡 [$noticeTitle]($noticeUrl)
- **주제**: 성큼 들어온 AI, 이제 '어떻게'를 물을 시간
  [$noticeTitle]($noticeUrl)
- **대상**: GIST 교직원 및 학생 누구나 [$noticeTitle]($noticeUrl).''';

        final prepared = prepareAnswerCitations(answer, const [noticeSource]);

        expect(prepared.badges, hasLength(1));
        expect(prepared.badges.single.label, 'Ziggle');
        expect(prepared.badges.single.title, noticeTitle);
        expect(prepared.badges.single.url, noticeUrl);
        expect(prepared.markdown, contains('\uE000CITE:0\uE001'));
        expect(prepared.markdown, isNot(contains(noticeUrl)));
        expect(prepared.markdown, isNot(contains(noticeTitle)));
        // 불릿 본문은 그대로 유지된다
        expect(prepared.markdown, contains('- **행사명**: 2026학년도 2학기 네 번째 런치 톡'));
        expect(
          prepared.markdown,
          contains("- **주제**: 성큼 들어온 AI, 이제 '어떻게'를 물을 시간"),
        );
        expect(prepared.markdown, contains('- **대상**: GIST 교직원 및 학생 누구나.'));
      },
    );

    test(
      'keeps repeated citations when used mid-sentence or with custom prose text',
      () {
        const answer =
            '첫 안내 [$noticeTitle]($noticeUrl).\n'
            '자세한 내용은 [$noticeTitle]($noticeUrl)에서 확인할 수 있고, '
            '[공지 원문]($noticeUrl)도 참고하세요.';

        final prepared = prepareAnswerCitations(answer, const [noticeSource]);

        expect(prepared.badges, hasLength(1));
        expect(prepared.markdown, contains('\uE000CITE:0\uE001'));
        // 문장 중간(주어/목적어)과 커스텀 문구 링크는 사라지지 않고 유지된다
        expect(
          prepared.markdown,
          contains('[$noticeTitle]($noticeUrl)에서 확인할 수 있고'),
        );
        expect(prepared.markdown, contains('[공지 원문]($noticeUrl)도 참고하세요.'));
      },
    );

    test('caps inline badges at 3 and hides trailing overflow citations', () {
      final sources = [
        for (var i = 1; i <= 4; i++)
          ChatSource(
            type: 'url',
            url: 'https://s$i.example.com/post',
            title: '출처 $i',
            kind: ChatSourceKind.web,
          ),
      ];

      final answer = [
        for (var i = 1; i <= 4; i++)
          '- 항목 $i [출처 $i](https://s$i.example.com/post)',
      ].join('\n');

      final prepared = prepareAnswerCitations(answer, sources);

      expect(prepared.badges, hasLength(kMaxInlineCitationBadges));
      expect(prepared.badges.map((b) => b.label).toList(), [
        's1.example.com',
        's2.example.com',
        's3.example.com',
      ]);
      // 4번째는 배지 한도 초과이며 문장 끝 출처 제목이므로 숨김 처리
      expect(prepared.markdown, contains('- 항목 4'));
      expect(prepared.markdown, isNot(contains('s4.example.com')));
    });

    test('ordinary non-citation links do not consume badge budget', () {
      final sources = [
        for (var i = 1; i <= 3; i++)
          ChatSource(
            type: 'url',
            url: 'https://ziggle.gistory.me/notice/$i',
            title: '공지 $i',
            kind: ChatSourceKind.notice,
          ),
      ];

      const answer =
          '먼저 [일반 링크](https://example.com/other)를 보고 '
          '[공지 1](https://ziggle.gistory.me/notice/1) '
          '[공지 2](https://ziggle.gistory.me/notice/2) '
          '[공지 3](https://ziggle.gistory.me/notice/3)';

      final prepared = prepareAnswerCitations(answer, sources);

      expect(prepared.badges, hasLength(3));
      expect(prepared.markdown, contains('[일반 링크](https://example.com/other)'));
    });

    test('ignores links inside fenced code blocks and inline code', () {
      const answer =
          '''```markdown
[$noticeTitle]($noticeUrl)
```
인라인 `[$noticeTitle]($noticeUrl)` 뒤 실제 출처 [$noticeTitle]($noticeUrl)''';

      final prepared = prepareAnswerCitations(answer, const [noticeSource]);

      expect(prepared.badges, hasLength(1));
      expect(
        prepared.markdown,
        contains('```markdown\n[$noticeTitle]($noticeUrl)\n```'),
      );
      expect(prepared.markdown, contains('`[$noticeTitle]($noticeUrl)`'));
      expect(prepared.markdown, endsWith('뒤 실제 출처 \uE000CITE:0\uE001'));
    });

    test('matches titles ignoring brackets, backslashes, and whitespace', () {
      const sourceWithBrackets = ChatSource(
        type: 'url',
        url: noticeUrl,
        title: '[인문사회과학부] 런치톡\\안내',
        kind: ChatSourceKind.notice,
      );
      const answer =
          '요약입니다 [ 인문사회과학부  런치톡 안내]($noticeUrl)\n'
          '- 세부 [ 인문사회과학부  런치톡 안내]($noticeUrl)';

      final prepared = prepareAnswerCitations(answer, const [
        sourceWithBrackets,
      ]);

      expect(prepared.badges, hasLength(1));
      expect(prepared.markdown, isNot(contains(noticeUrl)));
      expect(prepared.markdown, contains('- 세부'));
    });

    test(
      'hides repeated trailing Ziggle citations while streaming before sources arrive',
      () {
        const answer =
            '행사 공지입니다 [$noticeTitle]($noticeUrl)\n'
            '- 행사명: 런치 톡 [$noticeTitle]($noticeUrl)\n'
            '- 참고: [공지 원문]($noticeUrl)';

        final prepared = prepareAnswerCitations(answer, const []);

        expect(prepared.badges, hasLength(1));
        expect(prepared.badges.single.label, 'Ziggle');
        expect(prepared.markdown, contains('\uE000CITE:0\uE001'));
        expect(prepared.markdown, isNot(contains(noticeTitle)));
        // 커스텀 문구 링크는 숨기지 않고 유지된다
        expect(prepared.markdown, contains('[공지 원문]($noticeUrl)'));
      },
    );

    test(
      'leaves unsafe links untouched and changes citationKey when sources arrive',
      () {
        const answer =
            '위험 [클릭](javascript:alert(1)) 및 웹 [학사](https://www.gist.ac.kr/a)';

        final beforeSources = prepareAnswerCitations(answer, const []);
        final afterSources = prepareAnswerCitations(answer, const [
          ChatSource(
            type: 'url',
            url: 'https://www.gist.ac.kr/a',
            title: '학사',
            kind: ChatSourceKind.web,
          ),
        ]);

        expect(beforeSources.badges, isEmpty);
        expect(afterSources.badges, hasLength(1));
        expect(afterSources.badges.single.label, 'gist.ac.kr');
        expect(afterSources.markdown, contains('[클릭](javascript:alert(1))'));
        expect(afterSources.citationKey, isNot(beforeSources.citationKey));
      },
    );

    test('preserves balanced and escaped parentheses inside link URLs', () {
      const parenUrl = 'https://ziggle.gistory.me/notice/42?ref=(chat)';
      const escapedAnswer =
          r'안내 [공지](https://ziggle.gistory.me/notice/42?ref=\(chat\)) 끝';
      const balancedAnswer = '안내 [공지]($parenUrl) 끝';

      final balanced = prepareAnswerCitations(balancedAnswer, const []);
      expect(balanced.badges, hasLength(1));
      expect(balanced.badges.single.url, parenUrl);
      expect(balanced.markdown, '안내 \uE000CITE:0\uE001 끝');

      final escaped = prepareAnswerCitations(escapedAnswer, const []);
      expect(escaped.badges, hasLength(1));
      expect(escaped.badges.single.url, parenUrl);
      expect(escaped.markdown, '안내 \uE000CITE:0\uE001 끝');
    });

    test('tracks multi-backtick inline code spans and full fence lengths', () {
      // 2개 백틱 인라인 코드 안의 단일 백틱이 코드 보호를 끊지 않는다
      const inlineCode =
          '``x ` [공지](https://ziggle.gistory.me/notice/42)`` '
          '실제 [공지](https://ziggle.gistory.me/notice/42)';
      final inlinePrepared = prepareAnswerCitations(inlineCode, const []);
      expect(inlinePrepared.badges, hasLength(1));
      expect(
        inlinePrepared.markdown,
        startsWith('``x ` [공지](https://ziggle.gistory.me/notice/42)`` '),
      );
      expect(inlinePrepared.markdown, endsWith('실제 \uE000CITE:0\uE001'));

      // 4개 백틱 펜스 안의 3개 백틱 줄이나 뒤에 글자가 붙은 줄은 펜스를 닫지 않는다
      const nestedFence = '''````markdown
```
```` not-closing
[공지](https://ziggle.gistory.me/notice/42)
````
밖 [공지](https://ziggle.gistory.me/notice/42)''';
      final fencePrepared = prepareAnswerCitations(nestedFence, const []);
      expect(fencePrepared.badges, hasLength(1));
      expect(
        fencePrepared.markdown,
        contains('[공지](https://ziggle.gistory.me/notice/42)\n````'),
      );
      expect(fencePrepared.markdown, endsWith('밖 \uE000CITE:0\uE001'));
    });

    test(
      'changes citationKey when badge target URL changes even without sources',
      () {
        final first = prepareAnswerCitations(
          '안내 [공지](https://ziggle.gistory.me/notice/1)',
          const [],
        );
        final second = prepareAnswerCitations(
          '안내 [공지](https://ziggle.gistory.me/notice/2)',
          const [],
        );

        expect(first.markdown, second.markdown);
        expect(first.citationKey, isNot(second.citationKey));
      },
    );
  });
}
