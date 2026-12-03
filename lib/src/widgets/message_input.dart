import 'package:flutter/material.dart';

import '../api/chat_api_types.dart'
    show
        ChatImageAttachment,
        ImageValidationError,
        SendChatRequest,
        kMaxImageAttachments;
import '../config/gist_chatbot_config.dart';
import '../image/chat_image_picker.dart';
import 'attachment_popover.dart';
import 'pressable.dart';

/// 서버 한도를 넘었을 때 카운터 색 (전송 버튼도 함께 비활성화된다)
const _overLimitColor = Color(0xFFDC2626);

/// 메시지 입력창 + 이미지 첨부 + 전송/중지 버튼 (웹 위젯과 동일: 로딩 중엔 중지 버튼으로 전환)
class MessageInput extends StatefulWidget {
  const MessageInput({
    super.key,
    required this.onSend,
    required this.onStop,
    required this.colors,
    this.loading = false,
    this.placeholder = '이어서 질문해 주세요',
    this.enableImageAttachment = true,
    this.imagePicker,
  });

  final void Function(String text, {List<ChatImageAttachment> images}) onSend;
  final VoidCallback onStop;
  final GistChatbotColors colors;
  final bool loading;
  final String placeholder;
  final bool enableImageAttachment;

  /// 테스트에서 카메라·갤러리 선택기를 교체할 때 주입한다.
  final ChatImagePicker? imagePicker;

  @override
  State<MessageInput> createState() => _MessageInputState();
}

class _MessageInputState extends State<MessageInput> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  late final ChatImagePicker _picker =
      widget.imagePicker ?? DefaultChatImagePicker();

  final List<ChatImageAttachment> _attachments = [];
  String? _attachmentError;
  bool _picking = false;
  bool _hasText = false;

  /// 서버 기준 길이가 한도를 넘었는지 (보이는 글자 수는 한도 이내여도 넘을 수 있다)
  bool _tooLong = false;

  /// 서버가 받는 값(앞뒤 공백 제거)을 서버와 같은 방식으로 센 길이
  int get _serverLength => SendChatRequest.lengthOf(_controller.text.trim());

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final hasText = _controller.text.trim().isNotEmpty;
      final tooLong = _serverLength > SendChatRequest.maxQuestionLength;
      if (hasText != _hasText || tooLong != _tooLong) {
        setState(() {
          _hasText = hasText;
          _tooLong = tooLong;
        });
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pickImages(ChatImageSource source) async {
    if (_picking || widget.loading) return;
    final remaining = kMaxImageAttachments - _attachments.length;
    if (remaining <= 0) {
      setState(() {
        _attachmentError = '이미지는 최대 $kMaxImageAttachments장까지 첨부할 수 있습니다.';
      });
      return;
    }

    setState(() {
      _picking = true;
      _attachmentError = null;
    });

    final result = await _picker.pick(source, maxCount: remaining);
    if (!mounted) return;

    if (result.errorMessage != null) {
      setState(() {
        _picking = false;
        _attachmentError = result.errorMessage;
      });
      return;
    }

    var overflowed = result.overflowed;
    ImageValidationError? firstValidationError;
    final added = <ChatImageAttachment>[];

    for (final item in result.images) {
      if (_attachments.length + added.length >= kMaxImageAttachments) {
        overflowed = true;
        break;
      }
      final validated = ChatImageAttachment.validate(
        item.bytes,
        name: item.name,
      );
      if (validated.attachment != null) {
        added.add(validated.attachment!);
      } else {
        firstValidationError ??= validated.error;
      }
    }

    String? error;
    if (firstValidationError != null) {
      error = _validationErrorMessage(firstValidationError);
    } else if (overflowed) {
      error = '이미지는 최대 $kMaxImageAttachments장까지 첨부할 수 있습니다.';
    }

    setState(() {
      _picking = false;
      _attachments.addAll(added);
      _attachmentError = error;
    });
  }

  String _validationErrorMessage(ImageValidationError error) => switch (error) {
    ImageValidationError.empty => '빈 이미지 파일은 첨부할 수 없습니다.',
    ImageValidationError.tooLarge => '이미지는 장당 10MB 이하만 첨부할 수 있습니다.',
    ImageValidationError.unsupportedFormat =>
      'JPEG·PNG·WebP 형식의 정적 이미지만 첨부할 수 있습니다.',
  };

  void _removeAttachment(String id) {
    setState(() {
      _attachments.removeWhere((a) => a.id == id);
      _attachmentError = null;
    });
  }

  void _submit() {
    final text = _controller.text.trim();
    if ((text.isEmpty && _attachments.isEmpty) || widget.loading || _picking) {
      return;
    }
    if (SendChatRequest.lengthOf(text) > SendChatRequest.maxQuestionLength) {
      return;
    }
    final images = List<ChatImageAttachment>.from(_attachments);
    _controller.clear();
    if (_attachments.isNotEmpty || _attachmentError != null) {
      setState(() {
        _attachments.clear();
        _attachmentError = null;
      });
    }
    widget.onSend(text, images: images);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final canSend =
        (_hasText || _attachments.isNotEmpty) &&
        !_tooLong &&
        !widget.loading &&
        !_picking;
    final attachDisabled =
        widget.loading ||
        _picking ||
        _attachments.length >= kMaxImageAttachments;

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.background,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_attachmentError != null)
            _AttachmentErrorBanner(
              message: _attachmentError!,
              onDismiss: () => setState(() => _attachmentError = null),
            ),
          if (_attachments.isNotEmpty)
            _AttachmentPreviewStrip(
              attachments: _attachments,
              colors: colors,
              onRemove: _removeAttachment,
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.enableImageAttachment) ...[
                AttachmentPopoverButton(
                  colors: colors,
                  disabled: attachDisabled,
                  onSelect: _pickImages,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  maxLines: 4,
                  minLines: 1,
                  // 입력은 자르지 않는다(maxLength 없음). 자르면 앞뒤 공백까지 세어서,
                  // 공백을 지우고 보내면 한도 안인 질문의 끝이 잘려 나갈 수 있다.
                  // 카운터와 전송 가능 여부는 서버가 받는 값(앞뒤 공백 제거)의 서버 기준 길이로 판단한다.
                  // 이모지·NFD 한글이 섞이면 보이는 글자가 한도 이내여도 서버 기준으로는 넘을 수 있다.
                  // 평소에는 숨기고 한도에 가까워졌을 때만 보여 준다
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) {
                        const max = SendChatRequest.maxQuestionLength;
                        final length = _serverLength;
                        if (length < max * 0.9) return null;
                        return Text(
                          '$length / $max',
                          style: TextStyle(
                            fontSize: 11,
                            color: length > max
                                ? _overLimitColor
                                : colors.textSecondary,
                          ),
                        );
                      },
                  style: TextStyle(fontSize: 14, color: colors.text),
                  decoration: InputDecoration(
                    hintText: widget.placeholder,
                    hintStyle: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 14,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: colors.background,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: colors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: colors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: colors.primary, width: 1.5),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 40,
                height: 40,
                child: widget.loading
                    ? _RoundIconButton(
                        color: colors.primary,
                        icon: Icons.stop_rounded,
                        iconSize: 20,
                        tooltip: '응답 중지',
                        onTap: widget.onStop,
                      )
                    : _RoundIconButton(
                        color: canSend
                            ? colors.button
                            : colors.button.withValues(alpha: 0.5),
                        icon: Icons.arrow_upward_rounded,
                        iconSize: 24,
                        tooltip: '전송',
                        onTap: canSend ? _submit : null,
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 첨부 검증/권한 오류 인라인 배너 (RateLimitBanner와 같은 팔레트)
class _AttachmentErrorBanner extends StatelessWidget {
  const _AttachmentErrorBanner({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF7F1D1D),
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: '안내 닫기',
            child: Pressable(
              onTap: onDismiss,
              pressedScale: 0.88,
              child: const SizedBox(
                width: 22,
                height: 22,
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: Color(0xFF7F1D1D),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 전송 대기 중인 첨부 이미지 썸네일 행
class _AttachmentPreviewStrip extends StatelessWidget {
  const _AttachmentPreviewStrip({
    required this.attachments,
    required this.colors,
    required this.onRemove,
  });

  final List<ChatImageAttachment> attachments;
  final GistChatbotColors colors;
  final void Function(String id) onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 60,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: attachments.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final item = attachments[index];
            return _AttachmentThumbnail(
              attachment: item,
              colors: colors,
              onRemove: () => onRemove(item.id),
            );
          },
        ),
      ),
    );
  }
}

class _AttachmentThumbnail extends StatelessWidget {
  const _AttachmentThumbnail({
    required this.attachment,
    required this.colors,
    required this.onRemove,
  });

  final ChatImageAttachment attachment;
  final GistChatbotColors colors;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 60,
      height: 60,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.memory(
                  attachment.bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: colors.border.withValues(alpha: 0.35),
                    child: Icon(
                      Icons.image_outlined,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 3,
            right: 3,
            child: Tooltip(
              message: '이미지 제거',
              child: Pressable(
                onTap: onRemove,
                pressedScale: 0.85,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(
                    color: Color(0xBD0F172A),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.close_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.color,
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    this.onTap,
  });

  final Color color;
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onTap,
        pressedScale: 0.92,
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Center(
            child: Icon(icon, color: Colors.white, size: iconSize),
          ),
        ),
      ),
    );
  }
}
