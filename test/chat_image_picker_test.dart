import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gist_chatbot_flutter/src/image/chat_image_picker.dart';
import 'package:image_picker/image_picker.dart';

class _CountingXFile extends Fake implements XFile {
  _CountingXFile(this.name, this._bytes);

  @override
  final String name;
  final Uint8List _bytes;
  int readCount = 0;

  @override
  Future<Uint8List> readAsBytes() async {
    readCount++;
    return _bytes;
  }
}

class _FakePlatformPicker extends Fake implements ImagePicker {
  _FakePlatformPicker(this.files);

  final List<XFile> files;

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async => files;
}

void main() {
  test(
    'DefaultChatImagePicker caps file reads at maxCount and flags overflow',
    () async {
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final files = [
        for (var i = 0; i < 5; i++) _CountingXFile('img_$i.png', bytes),
      ];
      final picker = DefaultChatImagePicker(picker: _FakePlatformPicker(files));

      final result = await picker.pick(ChatImageSource.gallery, maxCount: 3);

      expect(result.errorMessage, isNull);
      expect(result.overflowed, isTrue);
      expect(result.images, hasLength(3));
      expect(result.images.map((i) => i.name), [
        'img_0.png',
        'img_1.png',
        'img_2.png',
      ]);
      // 4번째 이후 파일은 바이트를 아예 읽지 않는다
      expect(files[0].readCount, 1);
      expect(files[1].readCount, 1);
      expect(files[2].readCount, 1);
      expect(files[3].readCount, 0);
      expect(files[4].readCount, 0);
    },
  );
}
