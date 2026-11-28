import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gist_chatbot_flutter/src/api/chat_api_types.dart';
import 'package:gist_chatbot_flutter/src/config/gist_chatbot_config.dart';
import 'package:gist_chatbot_flutter/src/image/chat_image_picker.dart';
import 'package:gist_chatbot_flutter/src/widgets/message_input.dart';

final _validPng = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
  ),
);

class _FakeImagePicker implements ChatImagePicker {
  _FakeImagePicker(this._handler);

  final Future<ImagePickResult> Function(ChatImageSource source, int maxCount)
  _handler;
  ChatImageSource? lastSource;
  int? lastMaxCount;

  @override
  Future<ImagePickResult> pick(
    ChatImageSource source, {
    required int maxCount,
  }) {
    lastSource = source;
    lastMaxCount = maxCount;
    return _handler(source, maxCount);
  }
}

void main() {
  Future<List<({String text, List<ChatImageAttachment> images})>> pumpInput(
    WidgetTester tester, {
    bool enableImageAttachment = true,
    ChatImagePicker? imagePicker,
  }) async {
    final sent = <({String text, List<ChatImageAttachment> images})>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: MessageInput(
              onSend: (text, {images = const []}) =>
                  sent.add((text: text, images: images)),
              onStop: () {},
              colors: const GistChatbotColors(),
              enableImageAttachment: enableImageAttachment,
              imagePicker: imagePicker,
            ),
          ),
        ),
      ),
    );
    return sent;
  }

  testWidgets('blocks a question over the server limit', (tester) async {
    final sent = await pumpInput(tester);

    // 입력은 자르지 않고, 한도를 넘었다고 보여 준 뒤 전송을 막는다
    await tester.enterText(find.byType(TextField), 'a' * 4100);
    await tester.pump();
    expect(find.text('4100 / 4000'), findsOneWidget);

    await tester.tap(find.byTooltip('전송'));
    expect(sent, isEmpty);
  });

  testWidgets('hides the counter for ordinary questions', (tester) async {
    await pumpInput(tester);

    await tester.enterText(find.byType(TextField), '장학금 신청 기간 알려줘');
    await tester.pump();
    expect(find.textContaining('/ 4000'), findsNothing);
  });

  testWidgets('hides attach button when image attachment is disabled', (
    tester,
  ) async {
    await pumpInput(tester, enableImageAttachment: false);
    expect(find.byTooltip('이미지 첨부'), findsNothing);
  });

  testWidgets(
    'opens custom popover on tap, picks from camera or gallery, and sends image-only',
    (tester) async {
      final picker = _FakeImagePicker(
        (source, maxCount) async => ImagePickResult(
          images: [PickedImageData(bytes: _validPng, name: 'shot.png')],
        ),
      );
      final sent = await pumpInput(tester, imagePicker: picker);

      await tester.tap(find.byTooltip('이미지 첨부'));
      await tester.pumpAndSettle();
      expect(find.text('사진 촬영'), findsOneWidget);
      expect(find.text('갤러리에서 선택'), findsOneWidget);

      await tester.tap(find.text('사진 촬영'));
      await tester.pumpAndSettle();

      expect(picker.lastSource, ChatImageSource.camera);
      expect(picker.lastMaxCount, kMaxImageAttachments);
      // 프리뷰 썸네일과 제거 버튼 표시
      expect(find.byTooltip('이미지 제거'), findsOneWidget);

      // 텍스트 없이도 전송 가능
      await tester.tap(find.byTooltip('전송'));
      await tester.pump();

      expect(sent, hasLength(1));
      expect(sent.single.text, '');
      expect(sent.single.images, hasLength(1));
      expect(sent.single.images.single.mimeType, 'image/png');
      // 전송 후 프리뷰 초기화
      expect(find.byTooltip('이미지 제거'), findsNothing);
    },
  );

  testWidgets('removes a preview thumbnail and enforces 3-image cap', (
    tester,
  ) async {
    final picker = _FakeImagePicker(
      (source, maxCount) async => ImagePickResult(
        images: [
          for (var i = 0; i < 4; i++)
            PickedImageData(bytes: _validPng, name: 'img_$i.png'),
        ],
      ),
    );
    await pumpInput(tester, imagePicker: picker);

    await tester.tap(find.byTooltip('이미지 첨부'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('갤러리에서 선택'));
    await tester.pumpAndSettle();

    expect(picker.lastSource, ChatImageSource.gallery);
    expect(find.byTooltip('이미지 제거'), findsNWidgets(3));
    expect(find.textContaining('최대 3장'), findsOneWidget);

    // 3장이면 첨부 버튼 비활성화 → 탭해도 팝오버가 열리지 않는다
    await tester.tap(find.byTooltip('이미지 첨부'));
    await tester.pumpAndSettle();
    expect(find.text('사진 촬영'), findsNothing);

    // 한 장 제거하면 2장이 되고 다시 열 수 있다
    await tester.tap(find.byTooltip('이미지 제거').first);
    await tester.pump();
    expect(find.byTooltip('이미지 제거'), findsNWidgets(2));
  });

  testWidgets(
    'shows dismissible inline error banner for unsupported format and permission error',
    (tester) async {
      var mode = 'gif';
      final picker = _FakeImagePicker((source, maxCount) async {
        if (mode == 'gif') {
          return ImagePickResult(
            images: [
              PickedImageData(
                bytes: Uint8List.fromList(utf8.encode('GIF89a......')),
                name: 'anim.gif',
              ),
            ],
          );
        }
        return const ImagePickResult(
          errorMessage: '카메라 접근 권한이 필요합니다. 기기 설정에서 권한을 허용해주세요.',
        );
      });
      await pumpInput(tester, imagePicker: picker);

      await tester.tap(find.byTooltip('이미지 첨부'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('갤러리에서 선택'));
      await tester.pumpAndSettle();

      expect(find.textContaining('JPEG·PNG·WebP'), findsOneWidget);
      await tester.tap(find.byTooltip('안내 닫기'));
      await tester.pump();
      expect(find.textContaining('JPEG·PNG·WebP'), findsNothing);

      mode = 'denied';
      await tester.tap(find.byTooltip('이미지 첨부'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 촬영'));
      await tester.pumpAndSettle();
      expect(find.textContaining('카메라 접근 권한'), findsOneWidget);
    },
  );
}
