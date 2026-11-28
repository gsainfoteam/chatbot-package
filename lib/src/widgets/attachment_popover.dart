import 'package:flutter/material.dart';

import '../config/gist_chatbot_config.dart';
import '../image/chat_image_picker.dart';
import 'pressable.dart';

/// 입력창 왼쪽 이미지 첨부 버튼 + 커스텀 팝오버 메뉴.
///
/// Material의 `PopupMenuButton`·`showModalBottomSheet` 대신 `OverlayPortal`과
/// [GistChatbotColors] 팔레트로 웹 위젯과 같은 톤의 카드를 띄운다.
class AttachmentPopoverButton extends StatefulWidget {
  const AttachmentPopoverButton({
    super.key,
    required this.colors,
    required this.disabled,
    required this.onSelect,
  });

  final GistChatbotColors colors;
  final bool disabled;
  final void Function(ChatImageSource source) onSelect;

  @override
  State<AttachmentPopoverButton> createState() =>
      _AttachmentPopoverButtonState();
}

class _AttachmentPopoverButtonState extends State<AttachmentPopoverButton>
    with SingleTickerProviderStateMixin {
  final _portalController = OverlayPortalController();
  final _layerLink = LayerLink();
  late final AnimationController _animation;
  late final Animation<double> _curved;
  bool _focused = false;

  bool get _isOpen => _portalController.isShowing;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _curved = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
  }

  @override
  void didUpdateWidget(covariant AttachmentPopoverButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.disabled && _isOpen) {
      _closeImmediate();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_isOpen) {
      _close();
    } else {
      _open();
    }
  }

  void _open() {
    if (widget.disabled || _isOpen) return;
    _portalController.show();
    _animation.forward(from: 0);
    setState(() {});
  }

  Future<void> _close() async {
    if (!_isOpen) return;
    await _animation.reverse();
    if (!mounted) return;
    if (_portalController.isShowing) _portalController.hide();
    setState(() {});
  }

  void _closeImmediate() {
    _animation.stop();
    _animation.value = 0;
    if (_portalController.isShowing) _portalController.hide();
  }

  void _handleSelect(ChatImageSource source) {
    _closeImmediate();
    setState(() {});
    widget.onSelect(source);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final open = _isOpen;

    return OverlayPortal(
      controller: _portalController,
      overlayChildBuilder: (context) => _PopoverOverlay(
        link: _layerLink,
        animation: _curved,
        colors: colors,
        onDismiss: _close,
        onSelect: _handleSelect,
      ),
      child: CompositedTransformTarget(
        link: _layerLink,
        child: Tooltip(
          message: '이미지 첨부',
          excludeFromSemantics: true,
          child: Semantics(
            button: true,
            enabled: !widget.disabled,
            label: '이미지 첨부',
            child: FocusableActionDetector(
              enabled: !widget.disabled,
              onShowFocusHighlight: (focused) {
                if (_focused != focused) setState(() => _focused = focused);
              },
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    _toggle();
                    return null;
                  },
                ),
                DismissIntent: CallbackAction<DismissIntent>(
                  onInvoke: (_) {
                    if (_isOpen) _close();
                    return null;
                  },
                ),
              },
              child: Opacity(
                opacity: widget.disabled ? 0.4 : 1,
                child: Pressable(
                  onTap: widget.disabled ? null : _toggle,
                  pressedScale: 0.92,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: open
                          ? colors.primary.withValues(alpha: 0.10)
                          : colors.background,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _focused
                            ? colors.primary
                            : open
                            ? colors.primary.withValues(alpha: 0.30)
                            : colors.border,
                        width: _focused ? 1.5 : 1,
                      ),
                    ),
                    child: Center(
                      child: AnimatedRotation(
                        turns: open ? 0.125 : 0,
                        duration: const Duration(milliseconds: 140),
                        child: Icon(
                          Icons.add_rounded,
                          size: 22,
                          color: open ? colors.primary : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PopoverOverlay extends StatelessWidget {
  const _PopoverOverlay({
    required this.link,
    required this.animation,
    required this.colors,
    required this.onDismiss,
    required this.onSelect,
  });

  final LayerLink link;
  final Animation<double> animation;
  final GistChatbotColors colors;
  final VoidCallback onDismiss;
  final void Function(ChatImageSource source) onSelect;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 외부 영역 탭 시 팝오버 닫기
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: onDismiss,
            child: const SizedBox.expand(),
          ),
        ),
        CompositedTransformFollower(
          link: link,
          targetAnchor: Alignment.topLeft,
          followerAnchor: Alignment.bottomLeft,
          offset: const Offset(0, -8),
          showWhenUnlinked: false,
          child: FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
              alignment: Alignment.bottomLeft,
              child: Container(
                width: 176,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: colors.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x21000000),
                      blurRadius: 20,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: FocusTraversalGroup(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _PopoverItem(
                        icon: Icons.photo_camera_outlined,
                        label: '사진 촬영',
                        colors: colors,
                        onTap: () => onSelect(ChatImageSource.camera),
                        onDismiss: onDismiss,
                      ),
                      Container(
                        height: 1,
                        margin: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        color: colors.border.withValues(alpha: 0.7),
                      ),
                      _PopoverItem(
                        icon: Icons.photo_library_outlined,
                        label: '갤러리에서 선택',
                        colors: colors,
                        onTap: () => onSelect(ChatImageSource.gallery),
                        onDismiss: onDismiss,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PopoverItem extends StatefulWidget {
  const _PopoverItem({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
    required this.onDismiss,
  });

  final IconData icon;
  final String label;
  final GistChatbotColors colors;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  State<_PopoverItem> createState() => _PopoverItemState();
}

class _PopoverItemState extends State<_PopoverItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return Semantics(
      button: true,
      label: widget.label,
      child: FocusableActionDetector(
        onShowFocusHighlight: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              widget.onDismiss();
              return null;
            },
          ),
        },
        child: Pressable(
          onTap: widget.onTap,
          pressedScale: 0.97,
          child: Container(
            decoration: BoxDecoration(
              color: _focused
                  ? colors.primary.withValues(alpha: 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(widget.icon, size: 18, color: colors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: colors.text,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
