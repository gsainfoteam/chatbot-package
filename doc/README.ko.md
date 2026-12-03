> English documentation: [README.md](../README.md)

# gist_chatbot_flutter

GIST 챗봇 Flutter 패키지 - 웹 위젯과 동일한 채팅 경험을 앱에서 제공합니다.

앱 전용 API 명세에 맞춰 **appId 기반 세션 발급**, 스트리밍 질의, 답변 피드백/재생성을 지원합니다.

## 기능

- 웹 위젯과 동일한 채팅 UI (헤더, 자주 묻는 질문, 말풍선, 출처 배지/이미지)
- 마크다운 답변 렌더링 + SSE 스트리밍
- 이미지 첨부 (카메라 촬영 · 갤러리 선택, 정적 JPEG·PNG·WebP 최대 3장, 장당 10MiB 이하)
- 스트리밍 중지 (중지 버튼)
- 웹과 동일한 진행 문구 (시간 경과가 아닌 실제 SSE 검색·조사 단계에 따라 표시)
- 답변 피드백 (도움이 됐어요/안 됐어요) + BAD 시 1회 재생성
- 위젯 키 질문 한도에 걸리면 안내 배너와 재시도 카운트다운
- 대화 세션 유지 (SharedPreferences)
- 출처 링크/이미지를 외부 브라우저로 열기

## 설치

```yaml
dependencies:
  gist_chatbot_flutter: ^1.0.2
```

## 사용법

패키지는 트리거 UI(플로팅 버튼 등)를 제공하지 않습니다.
`GistChatbot` 인스턴스를 만들고, 앱의 아무 위젯에서나 `open()`을 호출하세요.

```dart
import 'package:flutter/material.dart';
import 'package:gist_chatbot_flutter/gist_chatbot_flutter.dart';

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key});

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  final _chatbot = GistChatbot(
    config: const GistChatbotConfig(
      widgetKey: 'wk_live_xxx',
      // appId 생략 시 package_info_plus로 자동 획득 (Android applicationId / iOS Bundle ID)
    ),
  );

  @override
  void dispose() {
    _chatbot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: () => _chatbot.open(context),
        child: const Icon(Icons.chat_bubble_rounded),
      ),
    );
  }
}
```

- `open(context)` — 챗봇 패널을 엽니다. 인스턴스가 살아 있는 동안 대화가 유지됩니다.
- `close()` — 패널을 닫습니다 (뒤로가기/배경 탭/헤더 ✕로도 닫힘).
- `isOpen` — 패널 표시 여부.
- `dispose()` — 대화와 리소스를 정리합니다.

## 설정 (GistChatbotConfig)

| 필드                | 필수 | 설명                                                             |
| ------------------- | ---- | ---------------------------------------------------------------- |
| `widgetKey`         | O    | 위젯 키 (대시보드에서 발급, 예: `wk_live_xxx`)                   |
| `apiBaseUrl`        | X    | 백엔드 API 베이스 URL. 기본값은 운영 서버 (dev 환경에서만 지정)  |
| `resourceCenterUrl` | X    | 출처 리소스 베이스 URL. 기본값은 운영 리소스 센터                |
| `appId`             | X    | 앱 식별자. null이면 package_info_plus로 자동 획득                |
| `accessToken`       | X    | OAuth 등 인증 토큰 (선택)                                        |
| `clientId`          | X    | 질문 한도를 공유할 사용자 ID (1~128자). 비우면 기기에 저장한 무작위 ID를 보냄 |
| `reportUrl`             | X    | 헤더 신고 버튼 URL (기본: cs.gistory.me)                         |
| `enableImageAttachment` | X    | 이미지 첨부(카메라·갤러리) 활성화 여부 (기본: `true`)            |
| `colors`                | X    | 색상 커스터마이징 (웹 위젯 CSS 변수와 동일한 팔레트)             |

### iOS 이미지 첨부 권한 설정

이미지 첨부는 `image_picker`를 통해 기본 활성화됩니다. iOS 앱의 `ios/Runner/Info.plist`에
아래 권한 설명을 추가하세요. 이미지 첨부를 쓰지 않는 앱은 `GistChatbotConfig`에서
`enableImageAttachment: false`로 끌 수 있습니다.

```xml
<key>NSCameraUsageDescription</key>
<string>질문에 첨부할 사진을 촬영하기 위해 카메라 권한이 필요합니다.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>질문에 첨부할 이미지를 선택하기 위해 사진 보관함 권한이 필요합니다.</string>
```

위젯 키만 넣으면 됩니다. 앱의 번들 ID(iOS) / applicationId(Android)가 챗봇 대시보드에
등록되어 있어야 하며, 미등록 시 채팅 화면에 안내 문구가 표시됩니다.

## API (앱 전용 명세)

- `POST /api/v1/widget/auth/session` — 세션 발급 (body: widgetKey, clientType: "app", appId, clientId)
- `GET /api/v1/widget/messages` — 대화 내역 조회 (스트림 완료 후 서버 메시지 ID 연결에 사용)
- `POST /api/v1/widget/messages/chat/stream` — 챗봇 질의 (SSE 스트리밍)
- `POST /api/v1/widget/messages/{id}/regenerate/stream` — 답변 재생성 (SSE 스트리밍)
- `PUT /api/v1/widget/messages/{id}/feedback` — 답변 피드백 (rating: GOOD | BAD)

질문 횟수는 위젯 키에 설정된 기간 한도를 따릅니다. 한도를 설정하지 않은 키는 제한이 없습니다.
한도를 넘기면 429 응답의 `limit`, `windowSeconds`, `retryAfterSeconds`로 안내 배너와
다시 질문할 수 있는 시각을 보여 줍니다. `limit`이 없는 429는 일시적인 요청 제한이며,
잠시 후 다시 시도하라는 안내를 보여 줍니다. 답변 재생성은 질문 횟수를 더 쓰지 않습니다.

세션 발급 때 `clientId`를 보냅니다. `GistChatbotConfig.clientId`를 지정하면 그 값을 쓰고,
비워 두면 이 기기에 저장한 무작위 ID를 다시 보냅니다. 같은 ID로 발급한 세션은 질문 한도를
함께 셉니다. 저장된 세션 토큰은 그 토큰을 발급한 위젯 키에서만 다시 씁니다.

## 라이선스

MIT
