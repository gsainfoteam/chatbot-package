import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// 이미지 선택 경로
enum ChatImageSource { camera, gallery }

/// 선택기에서 읽어 온 원본 이미지 바이트
class PickedImageData {
  const PickedImageData({required this.bytes, this.name});

  final Uint8List bytes;
  final String? name;
}

/// 이미지 선택 결과. 사용자가 취소하면 images가 비어 있고 errorMessage도 null이다.
class ImagePickResult {
  const ImagePickResult({this.images = const [], this.errorMessage});

  final List<PickedImageData> images;
  final String? errorMessage;
}

/// 카메라·갤러리 이미지 선택 추상화 (테스트에서 목으로 교체 가능)
abstract class ChatImagePicker {
  Future<ImagePickResult> pick(ChatImageSource source, {required int maxCount});
}

/// `image_picker` 기반 기본 구현.
///
/// 서버 정규화 기준(긴 변 최대 2048px, JPEG quality 90)에 맞춰 선택 시점에
/// 리사이즈·품질 옵션을 전달한다. iOS HEIC 사진도 JPEG로 변환되어 전달된다.
class DefaultChatImagePicker implements ChatImagePicker {
  DefaultChatImagePicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  static const double _maxDimension = 2048;
  static const int _imageQuality = 90;

  final ImagePicker _picker;

  @override
  Future<ImagePickResult> pick(
    ChatImageSource source, {
    required int maxCount,
  }) async {
    if (maxCount <= 0) return const ImagePickResult();
    try {
      final List<XFile> files;
      switch (source) {
        case ChatImageSource.camera:
          final file = await _picker.pickImage(
            source: ImageSource.camera,
            maxWidth: _maxDimension,
            maxHeight: _maxDimension,
            imageQuality: _imageQuality,
          );
          files = file == null ? const [] : [file];
        case ChatImageSource.gallery:
          if (maxCount == 1) {
            // pickMultiImage는 일부 플랫폼에서 limit >= 2를 요구한다
            final file = await _picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: _maxDimension,
              maxHeight: _maxDimension,
              imageQuality: _imageQuality,
            );
            files = file == null ? const [] : [file];
          } else {
            files = await _picker.pickMultiImage(
              limit: maxCount,
              maxWidth: _maxDimension,
              maxHeight: _maxDimension,
              imageQuality: _imageQuality,
            );
          }
      }

      if (files.isEmpty) return const ImagePickResult();

      final picked = <PickedImageData>[];
      for (final file in files) {
        picked.add(
          PickedImageData(bytes: await file.readAsBytes(), name: file.name),
        );
      }
      return ImagePickResult(images: picked);
    } on PlatformException catch (e) {
      debugPrint('GistChatbot: image picker failed (${e.code}) - ${e.message}');
      return ImagePickResult(errorMessage: _platformErrorMessage(e, source));
    } catch (e) {
      debugPrint('GistChatbot: image picker failed - $e');
      return const ImagePickResult(errorMessage: '이미지를 불러오지 못했습니다. 다시 시도해주세요.');
    }
  }

  static String _platformErrorMessage(
    PlatformException e,
    ChatImageSource source,
  ) {
    final code = e.code.toLowerCase();
    if (code.contains('camera') &&
        (code.contains('denied') || code.contains('restricted'))) {
      return '카메라 접근 권한이 필요합니다. 기기 설정에서 권한을 허용해주세요.';
    }
    if ((code.contains('photo') || code.contains('gallery')) &&
        (code.contains('denied') || code.contains('restricted'))) {
      return '사진 보관함 접근 권한이 필요합니다. 기기 설정에서 권한을 허용해주세요.';
    }
    if (code.contains('no_available_camera') ||
        code.contains('camera_unavailable') ||
        (source == ChatImageSource.camera && code.contains('unavailable'))) {
      return '이 기기에서는 카메라를 사용할 수 없습니다.';
    }
    return '이미지를 불러오지 못했습니다. 다시 시도해주세요.';
  }
}
