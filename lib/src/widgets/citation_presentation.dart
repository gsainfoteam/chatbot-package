import '../state/chat_message.dart';
import '../web_uri.dart';

/// 답변 본문 전체에서 배지로 표시할 최대 고유 출처 수 (웹 위젯과 동일)
const int kMaxInlineCitationBadges = 3;

/// 인라인 인용 배지 치환용 Private Use Area 토큰 패턴
final RegExp citationBadgeTokenPattern = RegExp('\uE000CITE:(\\d+)\uE001');

final _ziggleNoticePathPattern = RegExp(r'^/notice/[^/]+/?$');
final _trailingPunctuationPattern = RegExp(r'^[\s.,;:!?。]*$');
final _openFencePattern = RegExp(r'^\s*(`{3,}|~{3,})(.*)$');
final _closeFencePattern = RegExp(r'^\s*(`{3,}|~{3,})\s*$');
final _escapedParenPattern = RegExp(r'\\([()])');

/// 외부 링크의 표시·매칭 메타데이터 (웹 위젯 sourcePresentation.ts와 동일 규칙)
class ExternalLinkInfo {
  const ExternalLinkInfo({
    required this.href,
    required this.key,
    required this.hostname,
    required this.faviconUrl,
    required this.path,
    required this.isZiggleNotice,
  });

  final String href;

  /// URL 동등성 비교 키 (쿼리·해시 유지)
  final String key;
  final String hostname;
  final String faviconUrl;
  final String path;
  final bool isZiggleNotice;
}

/// 안전하게 표시할 수 있는 http(s) 외부 링크 정보를 추출한다.
/// 인증정보(`user:pass@`)가 포함되거나 http(s)가 아니면 null을 돌려준다.
ExternalLinkInfo? parseExternalLinkInfo(String? href) {
  if (href == null || href.isEmpty) return null;
  final uri = Uri.tryParse(href.trim());
  if (uri == null || !isWebUri(uri) || uri.userInfo.isNotEmpty) return null;

  final host = uri.host.toLowerCase();
  final hostname = host.replaceFirst(RegExp(r'^www\.'), '');
  String decodedPath = uri.path;
  try {
    decodedPath = Uri.decodeComponent(decodedPath);
  } catch (_) {
    // 잘못된 퍼센트 인코딩은 그대로 둔다
  }
  final path = decodedPath.split('/').where((s) => s.isNotEmpty).join(' › ');

  return ExternalLinkInfo(
    href: href,
    key: uri.toString(),
    hostname: hostname,
    faviconUrl: '${uri.origin}/favicon.ico',
    path: path,
    isZiggleNotice:
        host == 'ziggle.gistory.me' &&
        _ziggleNoticePathPattern.hasMatch(uri.path),
  );
}

/// 본문 링크와 정확히 일치하는 공지/웹 출처를 찾는다 (쿼리·해시 유지).
ChatSource? citationSourceFor(String? href, List<ChatSource> sources) {
  final link = parseExternalLinkInfo(href);
  if (link == null) return null;
  for (final source in sources) {
    if (source.kind == ChatSourceKind.document) continue;
    if (parseExternalLinkInfo(source.url)?.key == link.key) {
      return source;
    }
  }
  return null;
}

String _normalizeCitationLabel(String text) =>
    text.replaceAll(RegExp(r'[\[\]\\\s]'), '');

/// 본문 내 인라인 인용 배지 1개의 표시 데이터
class CitationBadgeData {
  const CitationBadgeData({
    required this.url,
    required this.label,
    required this.title,
    required this.link,
  });

  final String url;

  /// 칩에 표시하는 짧은 라벨 (`Ziggle` 또는 도메인명)
  final String label;

  /// 툴팁·스크린리더에 쓰는 원문 제목
  final String title;
  final ExternalLinkInfo link;
}

/// 인용 배지 치환 및 중복 출처 정리 결과
class PreparedAnswerCitations {
  const PreparedAnswerCitations({
    required this.markdown,
    required this.badges,
    required this.citationKey,
  });

  final String markdown;
  final List<CitationBadgeData> badges;

  /// 출처 메타데이터가 뒤늦게 도착했을 때 마크다운을 다시 파싱하기 위한 키
  final String citationKey;
}

/// 답변 본문의 출처 링크를 웹 위젯(`compactCitations`)과 동일한 규칙으로 정리한다.
///
/// - 답변 전체에서 같은 출처 URL은 최초 1회만, 전체 최대 3개까지만 인라인 배지로 표시한다.
/// - 이후 반복되거나 한도를 넘은 출처 링크 중 문장·항목 끝에 출처 제목 그대로 붙은
///   중복 링크는 숨긴다.
/// - 문장 중간의 주어·목적어처럼 쓰이거나 다른 문구(`공지 원문` 등)로 된 링크는
///   숨기지 않고 본문에 남겨 조용한 링크로 표시한다.
/// - 일반 링크(공지·등록 출처가 아닌 링크)는 배지 한도를 소모하지 않는다.
PreparedAnswerCitations prepareAnswerCitations(
  String text,
  List<ChatSource> sources,
) {
  final externalSources = [
    for (final s in sources)
      if (s.kind != ChatSourceKind.document) s,
  ];
  final citationKey = [
    for (final s in externalSources) '${s.url}\x1F${s.title ?? ''}',
  ].join('\x1E');

  // 원문에 혹시 있을지 모르는 Private Use Area 제어 문자는 제거
  final sanitized = text.replaceAll(RegExp('[\uE000\uE001]'), '');
  if (!sanitized.contains('](')) {
    return PreparedAnswerCitations(
      markdown: sanitized,
      badges: const [],
      citationKey: '$citationKey\x1D',
    );
  }

  final seenKeys = <String>{};
  final firstZiggleTitleByKey = <String, String>{};
  final badges = <CitationBadgeData>[];
  final lines = sanitized.split('\n');
  final outputLines = <String>[];
  String? activeFenceChar;
  var activeFenceLength = 0;

  bool isSourceLabel(String label, String url) {
    final source = citationSourceFor(url, externalSources);
    String? title = source?.title;
    if (title == null || title.isEmpty) {
      final link = parseExternalLinkInfo(url);
      if (link != null && link.isZiggleNotice) {
        title = firstZiggleTitleByKey[link.key];
      }
    }
    if (title == null || title.isEmpty) return false;
    return _normalizeCitationLabel(label) == _normalizeCitationLabel(title);
  }

  for (final line in lines) {
    if (activeFenceChar == null) {
      final openFence = _openFencePattern.firstMatch(line);
      if (openFence != null) {
        final marker = openFence.group(1)!;
        final info = openFence.group(2)!;
        // CommonMark: 백틱 여는 펜스의 정보 문자열에는 백틱이 올 수 없다
        if (marker[0] != '`' || !info.contains('`')) {
          activeFenceChar = marker[0];
          activeFenceLength = marker.length;
          outputLines.add(line);
          continue;
        }
      }
    } else {
      final closeFence = _closeFencePattern.firstMatch(line);
      if (closeFence != null) {
        final marker = closeFence.group(1)!;
        if (marker[0] == activeFenceChar &&
            marker.length >= activeFenceLength) {
          activeFenceChar = null;
          activeFenceLength = 0;
        }
      }
      outputLines.add(line);
      continue;
    }

    if (!line.contains('](')) {
      outputLines.add(line);
      continue;
    }

    // 인라인 코드 스팬(같은 길이의 여는/닫는 백틱 구간) 안의 링크는 건드리지 않는다
    final codeRanges = _findInlineCodeRanges(line);
    final matches = _findMarkdownLinks(line, codeRanges);
    if (matches.isEmpty) {
      outputLines.add(line);
      continue;
    }

    final actions = <_LinkAction>[];
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final label = match.label;
      final url = match.url;
      final link = parseExternalLinkInfo(url);
      final source = link != null
          ? citationSourceFor(url, externalSources)
          : null;
      final isCitation =
          link != null && (link.isZiggleNotice || source != null);

      if (!isCitation) {
        actions.add(const _LinkAction.keep());
        continue;
      }

      final quiet =
          seenKeys.contains(link.key) ||
          badges.length >= kMaxInlineCitationBadges;
      seenKeys.add(link.key);

      if (!quiet) {
        final badgeIndex = badges.length;
        final badgeLabel = link.isZiggleNotice ? 'Ziggle' : link.hostname;
        final trimmedLabel = label.trim();
        final badgeTitle = link.isZiggleNotice
            ? (source?.title ??
                  (trimmedLabel.isNotEmpty ? trimmedLabel : badgeLabel))
            : (trimmedLabel.isNotEmpty
                  ? trimmedLabel
                  : (source?.title ?? badgeLabel));
        if (link.isZiggleNotice && trimmedLabel.isNotEmpty) {
          firstZiggleTitleByKey.putIfAbsent(link.key, () => badgeTitle);
        }
        badges.add(
          CitationBadgeData(
            url: url,
            label: badgeLabel,
            title: badgeTitle,
            link: link,
          ),
        );
        actions.add(_LinkAction.badge(badgeIndex));
      } else {
        final hidden =
            isSourceLabel(label, url) &&
            _isTrailingSourceOnly(
              line: line,
              matches: matches,
              fromIndex: i,
              isSourceLabel: isSourceLabel,
            );
        actions.add(
          hidden ? const _LinkAction.hide() : const _LinkAction.keep(),
        );
      }
    }

    final buffer = StringBuffer();
    var cursor = 0;
    var removedAny = false;
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final action = actions[i];
      final before = line.substring(cursor, match.start);
      switch (action.kind) {
        case _LinkActionKind.keep:
          buffer.write(before);
          buffer.write(line.substring(match.start, match.end));
        case _LinkActionKind.badge:
          buffer.write(before);
          buffer.write('\uE000CITE:${action.badgeIndex}\uE001');
        case _LinkActionKind.hide:
          removedAny = true;
          // 숨긴 출처 바로 앞의 불필요한 공백은 함께 정리한다
          buffer.write(before.replaceFirst(RegExp(r'[ \t]+$'), ''));
      }
      cursor = match.end;
    }
    buffer.write(line.substring(cursor));

    final resultLine = buffer.toString();
    // 숨긴 출처만 있던 단독 줄이 비어 버리면 빈 줄을 남기지 않는다
    if (removedAny && resultLine.trim().isEmpty) {
      continue;
    }
    outputLines.add(resultLine);
  }

  // sources가 비어 있어도 배지 대상 URL·제목이 바뀌면 GptMarkdown 상태를 새로 만든다
  final badgeKey = [
    for (final b in badges) '${b.url}\x1F${b.label}\x1F${b.title}',
  ].join('\x1E');

  return PreparedAnswerCitations(
    markdown: outputLines.join('\n'),
    badges: badges,
    citationKey: '$citationKey\x1D$badgeKey',
  );
}

/// CommonMark §6.1 규칙에 따라 시작 백틱 수와 정확히 같은 길이의 닫는 백틱까지를 보호 범위로 찾는다.
List<(int, int)> _findInlineCodeRanges(String line) {
  final ranges = <(int, int)>[];
  var i = 0;
  while (i < line.length) {
    if (line.codeUnitAt(i) != 0x60) {
      i++;
      continue;
    }
    final start = i;
    while (i < line.length && line.codeUnitAt(i) == 0x60) {
      i++;
    }
    final runLen = i - start;

    var j = i;
    while (j < line.length) {
      if (line.codeUnitAt(j) != 0x60) {
        j++;
        continue;
      }
      final closeStart = j;
      while (j < line.length && line.codeUnitAt(j) == 0x60) {
        j++;
      }
      if (j - closeStart == runLen) {
        ranges.add((start, j));
        i = j;
        break;
      }
    }
  }
  return ranges;
}

/// 한 줄에서 코드 스팬 밖의 `[문구](URL)` 링크를 찾는다.
/// URL 내부의 균형 잡힌 괄호(`(...)`)와 이스케이프된 괄호(`\(`·`\)`)를 보존한다.
List<_MarkdownLinkMatch> _findMarkdownLinks(
  String line,
  List<(int, int)> codeRanges,
) {
  bool overlapsCode(int start, int end) =>
      codeRanges.any((r) => start < r.$2 && end > r.$1);

  final results = <_MarkdownLinkMatch>[];
  var i = 0;
  while (i < line.length) {
    final openBracket = line.indexOf('[', i);
    if (openBracket < 0) break;
    // 이미지 문법 `![alt](url)`이나 코드 스팬 내부는 제외
    if ((openBracket > 0 && line.codeUnitAt(openBracket - 1) == 0x21) ||
        overlapsCode(openBracket, openBracket + 1)) {
      i = openBracket + 1;
      continue;
    }

    final closeBracket = line.indexOf(']', openBracket + 1);
    if (closeBracket < 0) break;
    // 앞선 `[3] ... [공지](url)`처럼 라벨 안에 `[`가 또 있으면 안쪽 `[`부터 다시 본다
    final nestedOpen = line.indexOf('[', openBracket + 1);
    if (nestedOpen >= 0 && nestedOpen < closeBracket) {
      i = nestedOpen;
      continue;
    }
    if (closeBracket == openBracket + 1 ||
        closeBracket + 1 >= line.length ||
        line.codeUnitAt(closeBracket + 1) != 0x28 /* ( */ ) {
      i = closeBracket + 1;
      continue;
    }

    final urlStart = closeBracket + 2;
    var k = urlStart;
    var parenDepth = 0;
    var urlEnd = -1;
    while (k < line.length) {
      final ch = line.codeUnitAt(k);
      if (ch == 0x5C /* \ */ && k + 1 < line.length) {
        k += 2;
        continue;
      }
      if (ch == 0x20 || ch == 0x09) {
        break;
      }
      if (ch == 0x28 /* ( */ ) {
        parenDepth++;
      } else if (ch == 0x29 /* ) */ ) {
        if (parenDepth == 0) {
          urlEnd = k;
          break;
        }
        parenDepth--;
      }
      k++;
    }

    if (urlEnd <= urlStart) {
      i = closeBracket + 1;
      continue;
    }

    final end = urlEnd + 1;
    if (overlapsCode(openBracket, end)) {
      i = end;
      continue;
    }

    final label = line.substring(openBracket + 1, closeBracket);
    final rawUrl = line.substring(urlStart, urlEnd);
    final url = rawUrl.replaceAllMapped(_escapedParenPattern, (m) => m[1]!);
    results.add(
      _MarkdownLinkMatch(start: openBracket, end: end, label: label, url: url),
    );
    i = end;
  }
  return results;
}

class _MarkdownLinkMatch {
  const _MarkdownLinkMatch({
    required this.start,
    required this.end,
    required this.label,
    required this.url,
  });

  final int start;
  final int end;
  final String label;
  final String url;
}

/// 현재 링크 뒤에 같은 줄 끝까지 남은 요소가 모두 출처 제목 링크이거나 공백·문장부호뿐인지
bool _isTrailingSourceOnly({
  required String line,
  required List<_MarkdownLinkMatch> matches,
  required int fromIndex,
  required bool Function(String label, String url) isSourceLabel,
}) {
  var cursor = matches[fromIndex].end;
  for (var j = fromIndex + 1; j < matches.length; j++) {
    final next = matches[j];
    final between = line.substring(cursor, next.start);
    if (!_trailingPunctuationPattern.hasMatch(between)) return false;
    if (!isSourceLabel(next.label, next.url)) return false;
    cursor = next.end;
  }
  final tail = line.substring(cursor);
  return _trailingPunctuationPattern.hasMatch(tail);
}

enum _LinkActionKind { keep, badge, hide }

class _LinkAction {
  const _LinkAction.keep() : kind = _LinkActionKind.keep, badgeIndex = -1;
  const _LinkAction.hide() : kind = _LinkActionKind.hide, badgeIndex = -1;
  const _LinkAction.badge(this.badgeIndex) : kind = _LinkActionKind.badge;

  final _LinkActionKind kind;
  final int badgeIndex;
}
