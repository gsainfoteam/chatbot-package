import 'dart:math';
import 'dart:typed_data';

import '../web_uri.dart';

/// 앱용 세션 발급 요청 (clientType=app, appId 필수)
class CreateSessionRequest {
  const CreateSessionRequest({
    required this.widgetKey,
    this.clientType = 'app',
    required this.appId,
    this.clientId,
  });

  final String widgetKey;
  final String clientType;
  final String appId;

  /// 기기에 저장해 둔 무작위 ID. 같은 값을 보낸 세션끼리 질문 한도를 함께 센다.
  /// 없으면 보내지 않고, 서버는 세션마다 따로 센다.
  final String? clientId;

  Map<String, dynamic> toJson() => {
    'widgetKey': widgetKey,
    'clientType': clientType,
    'appId': appId,
    if (clientId != null) 'clientId': clientId,
  };
}

/// 세션 발급 응답
class CreateSessionResponse {
  const CreateSessionResponse({
    required this.sessionToken,
    required this.expiresIn,
  });

  factory CreateSessionResponse.fromJson(Map<String, dynamic> json) {
    return CreateSessionResponse(
      sessionToken: json['sessionToken'] as String,
      expiresIn: (json['expiresIn'] as num).toInt(),
    );
  }

  final String sessionToken;
  final int expiresIn;
}

/// 답변 피드백 값 (문제 해결 여부)
enum FeedbackRating { good, bad }

extension FeedbackRatingApi on FeedbackRating {
  String get apiValue => this == FeedbackRating.good ? 'GOOD' : 'BAD';

  static FeedbackRating? tryParse(String? value) {
    switch (value) {
      case 'GOOD':
        return FeedbackRating.good;
      case 'BAD':
        return FeedbackRating.bad;
    }
    return null;
  }
}

/// 서버 메시지 DTO
class ChatMessageDto {
  const ChatMessageDto({
    required this.id,
    required this.role,
    required this.content,
    this.feedback,
    this.createdAt,
    this.metadata,
  });

  factory ChatMessageDto.fromJson(Map<String, dynamic> json) {
    final feedback = json['feedback'];
    final createdAt = json['createdAt'];
    final metadata = json['metadata'];
    return ChatMessageDto(
      id: json['id'] as String? ?? '',
      role: json['role'] as String? ?? 'user',
      content: json['content'] as String? ?? '',
      feedback: FeedbackRatingApi.tryParse(
        feedback is String ? feedback : null,
      ),
      createdAt: createdAt is String ? createdAt : null,
      metadata: metadata is Map<String, dynamic>
          ? ChatMessageMetadata.fromJson(metadata)
          : null,
    );
  }

  final String id;
  final String role;
  final String content;
  final FeedbackRating? feedback;
  final String? createdAt;

  /// 저장된 조사 단계·출처. 오래된 메시지나 사용자 메시지에는 없을 수 있다.
  final ChatMessageMetadata? metadata;

  bool get isAssistant => role == 'assistant';
}

/// 히스토리 메시지의 metadata 중 화면에 쓰는 부분.
///
/// 실시간 이벤트와 같은 내용이 저장되지만 키가 다르다:
/// `step` → `steps`, `resources` → `resources`, `sources` → `sources`,
/// `web_sources` → `webSources`. 각 목록은 비어 있으면 키 자체가 없으므로
/// "없음"(null)과 "빈 목록"을 구분해 둔다.
/// model·usage·evaluation 같은 진단용 필드는 읽지 않는다.
class ChatMessageMetadata {
  const ChatMessageMetadata({
    this.steps,
    this.resources,
    this.notices,
    this.webSources,
    this.regeneratedFromMessageId,
  });

  factory ChatMessageMetadata.fromJson(Map<String, dynamic> json) {
    final steps = json['steps'];
    final resources = json['resources'];
    final regeneratedFrom = json['regeneratedFromMessageId'];
    return ChatMessageMetadata(
      steps: steps is List
          ? [
              for (final step in steps)
                if (step is Map<String, dynamic>) ?ResearchStep.tryParse(step),
            ]
          : null,
      resources: resources is List ? parseResources(resources) : null,
      notices: json['sources'] is List
          ? parseExternalSources(json['sources'], ChatSourceKind.notice)
          : null,
      webSources: json['webSources'] is List
          ? parseExternalSources(json['webSources'], ChatSourceKind.web)
          : null,
      regeneratedFromMessageId:
          regeneratedFrom is String && regeneratedFrom.isNotEmpty
          ? regeneratedFrom
          : null,
    );
  }

  /// 조사 단계의 최종 상태 (step 이벤트의 `type` 필드 없이 저장된다)
  final List<ResearchStep>? steps;
  final List<RawResource>? resources;
  final List<ChatSource>? notices;
  final List<ChatSource>? webSources;

  /// 재생성으로 만들어진 답변이면 원본 assistant 메시지 ID
  final String? regeneratedFromMessageId;

  /// 출처 목록이 하나라도 저장돼 있는지
  bool get hasSources =>
      resources != null || notices != null || webSources != null;

  /// 화면에 쓰는 순서(내부 문서 → 공지 → 웹)로 합친 출처
  List<ChatSource> resolveSources({String? resourceCenterUrl}) =>
      combineSources(
        resources: resources ?? const [],
        notices: notices ?? const [],
        webSources: webSources ?? const [],
        resourceCenterUrl: resourceCenterUrl,
      );
}

/// 대화 내역 조회 응답
class GetMessagesResponse {
  const GetMessagesResponse({required this.messages, this.nextCursor});

  factory GetMessagesResponse.fromJson(Map<String, dynamic> json) {
    final list = json['messages'];
    final nextCursor = json['nextCursor'];
    return GetMessagesResponse(
      messages: [
        if (list is List)
          for (final item in list)
            if (item is Map<String, dynamic>) ChatMessageDto.fromJson(item),
      ],
      nextCursor: nextCursor is String ? nextCursor : null,
    );
  }

  /// 최신순 (가장 최근 메시지가 맨 앞)
  final List<ChatMessageDto> messages;
  final String? nextCursor;
}

/// 요청당 첨부 가능한 최대 이미지 수 (백엔드 계약 기준)
const int kMaxImageAttachments = 3;

/// 이미지 1장당 최대 바이트 크기 (10MiB, 백엔드 계약 기준)
const int kMaxImageBytes = 10 * 1024 * 1024;

final _uuidRandom = Random.secure();

/// 이미지 첨부용 UUID v4 문자열을 생성한다.
String generateAttachmentId() {
  final bytes = List<int>.generate(16, (_) => _uuidRandom.nextInt(256));
  bytes[6] = (bytes[6] & 0x0F) | 0x40;
  bytes[8] = (bytes[8] & 0x3F) | 0x80;
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final s = [for (final b in bytes) hex(b)].join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-'
      '${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20, 32)}';
}

/// 이미지 바이트 검증 오류 유형
enum ImageValidationError { empty, tooLarge, unsupportedFormat }

/// 바이트 헤더로 정적 JPEG·PNG·WebP 여부를 판별한다.
///
/// GIF·HEIC·APNG(`acTL`)·애니메이션 WebP(`ANIM`/`ANMF`/VP8X animation bit) 등
/// 백엔드가 거부하는 형식은 null을 돌려준다.
String? detectStaticImageMimeType(Uint8List bytes) {
  if (bytes.length < 3) return null;

  // JPEG: FF D8 FF
  if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
    return 'image/jpeg';
  }

  // PNG: 89 50 4E 47 0D 0A 1A 0A (APNG의 acTL 청크가 있으면 거부)
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    final data = ByteData.sublistView(bytes);
    var offset = 8;
    while (offset + 12 <= bytes.length) {
      final length = data.getUint32(offset, Endian.big);
      final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
      if (type == 'acTL') return null;
      if (type == 'IEND') break;
      final next = offset + 12 + length;
      if (next <= offset || next > bytes.length) break;
      offset = next;
    }
    return 'image/png';
  }

  // WebP: RIFF....WEBP (VP8X 애니메이션 플래그 또는 ANIM/ANMF 청크가 있으면 거부)
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    final data = ByteData.sublistView(bytes);
    var offset = 12;
    while (offset + 8 <= bytes.length) {
      final fourCc = String.fromCharCodes(bytes, offset, offset + 4);
      final chunkSize = data.getUint32(offset + 4, Endian.little);
      if (fourCc == 'ANIM' || fourCc == 'ANMF') return null;
      if (fourCc == 'VP8X' && offset + 8 < bytes.length) {
        final flags = bytes[offset + 8];
        if ((flags & 0x02) != 0) return null;
      }
      final paddedSize = chunkSize + (chunkSize.isOdd ? 1 : 0);
      final next = offset + 8 + paddedSize;
      if (next <= offset || next > bytes.length) break;
      offset = next;
    }
    return 'image/webp';
  }

  return null;
}

/// 사용자 질문에 첨부하는 이미지 항목
class ChatImageAttachment {
  const ChatImageAttachment({
    required this.id,
    required this.bytes,
    required this.mimeType,
    this.name,
  });

  /// 백엔드 manifest와 `image_<id>` 파일 필드를 맞추는 UUID
  final String id;
  final Uint8List bytes;

  /// 실제 이미지 포맷과 일치하는 MIME 타입 (`image/jpeg` | `image/png` | `image/webp`)
  final String mimeType;
  final String? name;

  String get _extension => switch (mimeType) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => 'jpg',
  };

  /// 멀티파트 업로드 시 파일명. 비어 있으면 UUID와 확장자로 채운다.
  String get filename {
    final trimmed = name?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return '$id.$_extension';
  }

  /// 바이트 크기와 매직 바이트를 검증해 첨부 객체를 만든다.
  static ({ChatImageAttachment? attachment, ImageValidationError? error})
  validate(Uint8List bytes, {String? name, String? id}) {
    if (bytes.isEmpty) {
      return (attachment: null, error: ImageValidationError.empty);
    }
    if (bytes.length > kMaxImageBytes) {
      return (attachment: null, error: ImageValidationError.tooLarge);
    }
    final mimeType = detectStaticImageMimeType(bytes);
    if (mimeType == null) {
      return (attachment: null, error: ImageValidationError.unsupportedFormat);
    }
    return (
      attachment: ChatImageAttachment(
        id: id ?? generateAttachmentId(),
        bytes: bytes,
        mimeType: mimeType,
        name: name,
      ),
      error: null,
    );
  }
}

/// 서버 길이 계산용 (validator.js isLength와 같은 UTF-16 코드 유닛 기준 정규식)
final _presentationSequence = RegExp('[^\u{FE0F}\u{FE0E}][\u{FE0F}\u{FE0E}]');
final _surrogatePair = RegExp('[\uD800-\uDBFF][\uDC00-\uDFFF]');

/// 채팅 메시지 전송 요청
class SendChatRequest {
  const SendChatRequest({this.question = '', this.images = const []});

  /// 서버가 받는 질문 최대 길이 ([lengthOf] 기준). 넘으면 400으로 거절된다.
  static const maxQuestionLength = 4000;

  /// 서버(class-validator `@MaxLength` → validator.js `isLength`)와 같은 방식으로 센 길이.
  /// UTF-16 길이에서 서로게이트 쌍과 "글자 + 이모지 표시 선택자(U+FE0E/FE0F)"를 한 자로 친다.
  /// 화면에 보이는 글자 수와 같거나 크다. 예: 👍🏽 = 2, 👨‍👩‍👧‍👦 = 7, NFD 한글 '한' = 3
  static int lengthOf(String question) =>
      question.length -
      _presentationSequence.allMatches(question).length -
      _surrogatePair.allMatches(question).length;

  final String question;
  final List<ChatImageAttachment> images;

  bool get hasImages => images.isNotEmpty;

  Map<String, dynamic> toJson() => {'question': question};

  /// 멀티파트 `payload` 필드 JSON. 이미지가 있을 때 question이 비어 있으면 생략한다.
  Map<String, dynamic> toMultipartPayload() {
    final trimmed = question.trim();
    return {
      if (trimmed.isNotEmpty) 'question': trimmed,
      'images': [
        for (final image in images) {'id': image.id},
      ],
    };
  }
}

/// 출처 종류. URL 조립 규칙이 서로 다르므로 구분한다.
/// - document: 내부 참고 문서 (resources 이벤트, 리소스 센터 경로)
/// - notice: Ziggle 공지 (sources 이벤트, 절대 URL 그대로)
/// - web: 웹 검색 출처 (web_sources 이벤트, 절대 URL 그대로)
enum ChatSourceKind { document, notice, web }

/// 참고 자료
class ChatSource {
  const ChatSource({
    required this.type,
    required this.url,
    this.title,
    this.kind = ChatSourceKind.document,
    this.official = false,
  });

  /// 'url' | 'image'
  final String type;
  final String url;
  final String? title;
  final ChatSourceKind kind;

  /// 웹 출처가 서버에 설정된 학교 공식 도메인인지. 내용의 정확성을 보증하지 않는다.
  final bool official;

  bool get isImage => type == 'image';
}

/// 조사 단계 상태. stopped는 서버가 보내지 않는 클라이언트 전용 상태
/// (사용자가 중지했을 때 running으로 남은 단계를 닫을 때 사용).
enum ResearchStepStatus { running, done, failed, stopped }

/// 에이전트 조사 진행 단계 (SSE step 이벤트)
class ResearchStep {
  const ResearchStep({
    required this.id,
    required this.kind,
    required this.label,
    required this.status,
    this.thought,
    this.resultCount,
  });

  /// 형식이 맞지 않으면 null (알 수 없는 status 포함)
  static ResearchStep? tryParse(Map<String, dynamic> json) {
    final id = json['id'];
    final label = json['label'];
    if (id is! String || id.isEmpty || label is! String) return null;

    final ResearchStepStatus status;
    switch (json['status']) {
      case 'running':
        status = ResearchStepStatus.running;
      case 'done':
        status = ResearchStepStatus.done;
      case 'failed':
        status = ResearchStepStatus.failed;
      default:
        return null;
    }

    final kind = json['kind'];
    final thought = json['thought'];
    final resultCount = json['resultCount'];
    return ResearchStep(
      id: id,
      kind: kind is String ? kind : '',
      label: label,
      status: status,
      thought: thought is String && thought.trim().isNotEmpty ? thought : null,
      resultCount: resultCount is num ? resultCount.toInt() : null,
    );
  }

  /// 요청 내 단계 키. 같은 id는 같은 단계다.
  final String id;

  /// research | search_documents | search_notices | get_notice | search_web | 이후 추가될 값
  final String kind;

  /// 서버가 만든 진행 문구
  final String label;
  final ResearchStepStatus status;

  /// 선택적 행동 설명 (보조 문구). 답변 본문에 합치지 않는다.
  final String? thought;

  /// 선택적 결과 수. 0도 유효하다.
  final int? resultCount;

  ResearchStep withStatus(ResearchStepStatus status) => ResearchStep(
    id: id,
    kind: kind,
    label: label,
    status: status,
    thought: thought,
    resultCount: resultCount,
  );
}

/// 같은 id의 단계는 덮어쓰고, 새 단계는 처음 본 순서대로 뒤에 붙인다.
List<ResearchStep> upsertStep(List<ResearchStep> steps, ResearchStep step) {
  final index = steps.indexWhere((s) => s.id == step.id);
  if (index < 0) return [...steps, step];
  return [...steps]..[index] = step;
}

/// 아직 running인 단계를 주어진 상태로 닫는다 (완료·오류·중지 뒤에 로딩이 남지 않도록).
List<ResearchStep> settleRunningSteps(
  List<ResearchStep> steps,
  ResearchStepStatus status,
) {
  if (!steps.any((s) => s.status == ResearchStepStatus.running)) return steps;
  return [
    for (final s in steps)
      s.status == ResearchStepStatus.running ? s.withStatus(status) : s,
  ];
}

/// sources / web_sources 이벤트 항목을 출처로 변환한다.
/// 외부에서 그대로 여는 링크이므로 http(s) 절대 URL만 허용하고, URL 기준으로 중복을 제거한다.
List<ChatSource> parseExternalSources(Object? raw, ChatSourceKind kind) {
  if (raw is! List) return const [];
  final byUrl = <String, ChatSource>{};
  for (final item in raw) {
    if (item is! Map<String, dynamic>) continue;
    final url = item['url'];
    if (url is! String) continue;
    final uri = Uri.tryParse(url);
    if (uri == null || !isWebUri(uri)) continue;

    final title = item['title'];
    byUrl[url] = ChatSource(
      type: 'url',
      url: url,
      // 제목이 없으면 비워 둔다. 배지가 URL 대신 호스트명을 보여 준다
      title: title is String && title.trim().isNotEmpty ? title : null,
      kind: kind,
      // official이 없거나 잘못 오면 비공식으로 취급 (공식으로 잘못 표시하지 않도록)
      official: kind == ChatSourceKind.web && item['official'] == true,
    );
  }
  return byUrl.values.toList();
}

/// resources 이벤트(또는 metadata.resources) 항목을 원본 리소스로 변환한다.
/// 경로(url)가 없는 항목은 열 수 없으므로 버린다.
List<RawResource> parseResources(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map<String, dynamic>)
        if (item['url'] case final String url when url.isNotEmpty)
          RawResource.fromJson(item),
  ];
}

/// 세 종류의 출처를 화면 순서(내부 문서 → 공지 → 웹)로 합친다.
/// 내부 문서만 리소스 센터 경로로 조립하고, 공지·웹은 받은 URL을 그대로 쓴다.
List<ChatSource> combineSources({
  List<RawResource> resources = const [],
  List<ChatSource> notices = const [],
  List<ChatSource> webSources = const [],
  String? resourceCenterUrl,
}) => [
  for (final resource in resources)
    resolveSource(resource, resourceCenterUrl: resourceCenterUrl),
  ...notices,
  ...webSources,
];

/// 스트림 완료 후 최종 응답
class SendChatResponse {
  const SendChatResponse({
    required this.answer,
    this.sources = const [],
    this.steps = const [],
    this.serverMessageId,
  });

  final String answer;

  /// 내부 문서 → 공지 → 웹 순서
  final List<ChatSource> sources;

  /// 조사 단계의 최종 상태 (조사 없이 답한 경우 비어 있음)
  final List<ResearchStep> steps;

  /// `message_metadata` SSE 이벤트가 전달한 서버 답변 메시지 ID (이미지 경로 등)
  final String? serverMessageId;
}

/// SSE 스트림의 resources 이벤트 원본 항목
class RawResource {
  const RawResource({required this.url, this.path, this.formats = const []});

  factory RawResource.fromJson(Map<String, dynamic> json) {
    final url = json['url'];
    final path = json['path'];
    final formats = json['formats'];
    return RawResource(
      url: url is String ? url : '',
      path: path is String ? path : null,
      formats: [
        if (formats is List)
          for (final format in formats) format.toString().toLowerCase(),
      ],
    );
  }

  /// 이미 URL 인코딩된 리소스 경로. 다시 인코딩하지 않는다.
  final String url;
  final String? path;
  final List<String> formats;
}

/// 퍼센트 인코딩을 푼다. 잘못된 16진수(`%ZZ`)나 UTF-8이 아닌 바이트(`%FF`)면 null
String? _tryDecodeComponent(String value) {
  try {
    return Uri.decodeComponent(value);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
}

/// 웹 위젯과 동일한 규칙으로 리소스를 출처로 변환한다.
/// resourceCenterUrl이 있으면 `{base}/resource/{cleanPath}` 형태의 URL을 조립하고,
/// 없으면 원본 url을 그대로 사용한다.
ChatSource resolveSource(RawResource resource, {String? resourceCenterUrl}) {
  final url = resource.url;

  var path = url;
  final parsed = Uri.tryParse(url);
  if (parsed != null && parsed.hasAuthority) {
    path = parsed.path;
  }
  var cleanPath = path.startsWith('/') ? path.substring(1) : path;

  final lower = cleanPath.toLowerCase();
  final hasExt = lower.endsWith('.pdf') || lower.endsWith('.png');
  if (!hasExt) {
    if (resource.formats.contains('png')) {
      cleanPath = '$cleanPath.png';
    } else {
      cleanPath = '$cleanPath.pdf';
    }
  }

  final finalUrl = resourceCenterUrl != null && resourceCenterUrl.isNotEmpty
      ? '${resourceCenterUrl.endsWith('/') ? resourceCenterUrl.substring(0, resourceCenterUrl.length - 1) : resourceCenterUrl}/resource/$cleanPath'
      : url;
  final isImage = cleanPath.toLowerCase().endsWith('.png');

  var title = resource.path;
  if (title == null || title.isEmpty) {
    final parts = cleanPath.split('/');
    var fileName = parts.isNotEmpty ? parts.last : '참고자료';
    if (fileName.isEmpty) fileName = '참고자료';
    // 퍼센트 인코딩이 깨져 있으면 디코딩하지 않고 그대로 보여 준다
    fileName = (_tryDecodeComponent(fileName) ?? fileName).replaceAll(
      RegExp(r'\.(pdf|png|jpg|jpeg)$', caseSensitive: false),
      '',
    );
    title = fileName.length > 20 ? '${fileName.substring(0, 20)}...' : fileName;
  }

  return ChatSource(
    type: isImage ? 'image' : 'url',
    url: finalUrl,
    title: title,
    kind: ChatSourceKind.document,
  );
}
