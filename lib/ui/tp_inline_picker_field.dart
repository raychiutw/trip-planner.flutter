import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../theme/button_styles.dart';
import '../theme/tokens.dart';

/// 同一張表單上的日期與時間欄位共用的展開群組。
///
/// 值是「目前展開的那一顆」的識別權杖;`null` 表示全部收合。共用同一個
/// instance 的欄位因此不可能同時展開 —— 展開第二顆時第一顆自動收起,否則版面
/// 會被兩座選擇器推到看不見。
class TpTimeFieldGroup extends ValueNotifier<Object?> {
  TpTimeFieldGroup() : super(null);
}

/// 名稱在左、值膠囊在右，點膠囊在欄位下方就地展開 [pickerBuilder]。
///
/// `TpCompactTimeField` 與 `TpCompactDateField` 的共同版面；畫面用那兩個。
class TpInlinePickerField extends StatefulWidget {
  const TpInlinePickerField({
    super.key,
    required this.label,
    this.semanticLabel,
    required this.display,
    required this.pickerName,
    required this.pickerBuilder,
    this.group,
    this.enabled = true,
    this.buttonKey,
    this.clearKey,
    this.onCleared,
    this.errorKey,
    this.errorText,
    this.onExpand,
    this.rowPadding = EdgeInsets.zero,
  });

  final String label;

  /// 同一頁有兩組日期時，讀屏與清除鈕用的完整名稱（「出發日期」）。
  final String? semanticLabel;

  /// 膠囊上的目前值。
  final String display;

  /// 讀屏提示與清除鈕用的名稱（「時間」「日期」）。
  final String pickerName;
  final WidgetBuilder pickerBuilder;
  final TpTimeFieldGroup? group;
  final bool enabled;
  final Key? buttonKey;
  final Key? clearKey;

  /// 給了才有清除鈕。
  final VoidCallback? onCleared;
  final Key? errorKey;
  final String? errorText;

  /// 展開前呼叫一次。
  final VoidCallback? onExpand;

  /// 只加在名稱與值那一列；選擇器用滿寬度，月曆每一格才夠大。
  final EdgeInsets rowPadding;

  @override
  State<TpInlinePickerField> createState() => _TpInlinePickerFieldState();
}

class _TpInlinePickerFieldState extends State<TpInlinePickerField> {
  TpTimeFieldGroup? _ownedGroup;

  TpTimeFieldGroup get _group =>
      widget.group ?? (_ownedGroup ??= TpTimeFieldGroup());

  bool get _isExpanded => _group.value == this;

  @override
  void dispose() {
    _ownedGroup?.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_isExpanded) {
      _group.value = null;
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    widget.onExpand?.call();
    _group.value = this;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Object?>(
      valueListenable: _group,
      builder: (context, _, _) {
        final theme = Theme.of(context);
        final expanded = _isExpanded && widget.enabled;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: widget.rowPadding,
              child: _buildRow(context, expanded: expanded),
            ),
            AnimatedSize(
              duration: TpMotion.resolve(context, TpMotion.normal),
              curve: TpMotion.appleEase,
              alignment: Alignment.topCenter,
              child: expanded
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Divider(
                          key: const ValueKey('tp-compact-time-hairline'),
                          height: TpSpacing.s2,
                          thickness: 0.5,
                          color: theme.colorScheme.outlineVariant,
                        ),
                        widget.pickerBuilder(context),
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
            if (widget.errorText case final error?)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.rowPadding.left + TpSpacing.s2,
                  TpSpacing.s1,
                  widget.rowPadding.right,
                  widget.rowPadding.bottom,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    key: widget.errorKey,
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildRow(BuildContext context, {required bool expanded}) {
    final theme = Theme.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: TpSpacing.s2,
      runSpacing: TpSpacing.s2,
      children: [
        Text(widget.label, style: theme.textTheme.bodyLarge),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (widget.onCleared != null)
              IconButton(
                key: widget.clearKey,
                onPressed: widget.enabled ? widget.onCleared : null,
                tooltip:
                    '清除${widget.semanticLabel ?? '${widget.label}${widget.pickerName}'}',
                icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 18),
                color: theme.colorScheme.onSurfaceVariant,
              ),
            TextButton(
              key: widget.buttonKey,
              onPressed: widget.enabled ? _toggle : null,
              style: tpButtonStyle(
                theme,
                size: TpButtonSize.value,
                role: TpButtonRole.secondary,
              ),
              child: Semantics(
                label: widget.semanticLabel,
                hint: expanded
                    ? '點兩下收合${widget.pickerName}選擇'
                    : '點兩下展開${widget.pickerName}選擇',
                child: Text(widget.display),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
