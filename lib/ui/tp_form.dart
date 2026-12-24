/// 表單版面：欄位依主題分組，每組一張圓角卡片，名稱在左、目前值在右
/// （`DESIGN.md` §4.3「表單版面」）。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInputFormatter;

import '../theme/tokens.dart';
import 'dynamic_type.dart';
import 'tp_settings_group.dart' show TpGroupedSurface;

const _rowMinHeight = 52.0;
const _rowPadding = EdgeInsets.symmetric(
  horizontal: TpSpacing.s4,
  vertical: TpSpacing.s2,
);

/// 一組欄位：標題、圓角卡片與下方說明。[children] 每項是卡片裡的一列。
class TpFormSection extends StatelessWidget {
  const TpFormSection({
    super.key,
    this.title,
    this.footer,
    this.error,
    this.noteKey,
    this.fullWidthSeparators = false,
    required this.children,
  });

  final String? title;
  final String? footer;

  /// 這一組的錯誤（紅字，會宣告），顯示在卡片下方。
  final String? error;

  /// 下方說明的 key；有錯誤時給錯誤。
  final Key? noteKey;

  /// 分隔線不縮排（表格）。
  final bool fullWidthSeparators;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget note(String text, Color color, {Key? key}) => Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        TpSpacing.s2,
        TpSpacing.s4,
        0,
      ),
      child: Text(
        text,
        key: key,
        style: theme.textTheme.bodySmall?.copyWith(color: color),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: TpSpacing.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title?)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                0,
                TpSpacing.s4,
                TpSpacing.s2,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          TpGroupedSurface(
            separatorIndent: fullWidthSeparators ? 0 : TpSpacing.s4,
            separatorEndIndent: fullWidthSeparators ? 0 : TpSpacing.s4,
            children: children,
          ),
          if (error case final error?)
            Semantics(
              liveRegion: true,
              child: note(error, theme.colorScheme.error, key: noteKey),
            ),
          if (footer case final footer?)
            note(
              footer,
              theme.colorScheme.onSurfaceVariant,
              key: error == null ? noteKey : null,
            ),
        ],
      ),
    );
  }
}

enum TpFormRowRole {
  /// 名稱與目前值。
  value,

  /// 整列是一個動作（「加到最前」）。
  action,

  /// 刪除：放最下方、自成一組。
  destructive,
}

/// 卡片裡的一列。[onTap] 給了就整列可點；[value] 旁會有 ›，代表往下一步。
class TpFormRow extends StatelessWidget {
  const TpFormRow({
    super.key,
    required this.label,
    this.subtitle,
    this.value,
    this.leading,
    this.trailing,
    this.onTap,
    this.role = TpFormRowRole.value,
    this.enabled = true,
    this.emphasized = false,
  });

  final String label;
  final String? subtitle;
  final String? value;
  final Widget? leading;

  /// 取代 ›。放得了按鈕的前提是這一列本身不可點。
  final Widget? trailing;
  final VoidCallback? onTap;
  final TpFormRowRole role;

  /// 暫時不能用的動作：變淡，讀屏讀成停用。
  final bool enabled;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final layout = TpFormRowLayout(
      label: label,
      subtitle: subtitle,
      value: value,
      leading: leading,
      enabled: enabled,
      labelColor: switch (role) {
        _ when !enabled => null,
        TpFormRowRole.value => null,
        TpFormRowRole.action => scheme.primary,
        TpFormRowRole.destructive => scheme.error,
      },
      emphasized: emphasized || role != TpFormRowRole.value,
      trailing:
          trailing ??
          (onTap != null && role == TpFormRowRole.value
              ? Icon(
                  CupertinoIcons.chevron_forward,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                )
              : null),
    );
    if (onTap == null) return layout;
    final tap = enabled ? onTap : null;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      value: [?subtitle, ?value].join('，'),
      onTap: tap,
      excludeSemantics: true,
      child: InkWell(onTap: tap, child: layout),
    );
  }
}

/// 多選列：左邊圓形勾選，整列可點。[onChanged] 為 null 時停用。
class TpFormCheckRow extends StatelessWidget {
  const TpFormCheckRow({
    super.key,
    required this.label,
    this.subtitle,
    this.value,
    required this.checked,
    required this.onChanged,
  });

  final String label;
  final String? subtitle;
  final String? value;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final toggle = onChanged == null ? null : () => onChanged!(!checked);
    return Semantics(
      container: true,
      checked: checked,
      enabled: toggle != null,
      label: [label, ?subtitle, ?value].join('，'),
      onTap: toggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: toggle,
        child: TpFormRowLayout(
          label: label,
          subtitle: subtitle,
          value: value,
          enabled: toggle != null,
          leading: Icon(
            checked
                ? CupertinoIcons.checkmark_circle_fill
                : CupertinoIcons.circle,
            size: 24,
            color: toggle == null
                ? scheme.onSurface.withAlpha(TpDisabled.contentAlpha)
                : checked
                ? scheme.tintFill
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class TpFormChoiceRow extends StatelessWidget {
  const TpFormChoiceRow({
    super.key,
    this.lead,
    this.leading,
    required this.label,
    this.subtitle,
    this.value,
    required this.selected,
    required this.onSelected,
  });

  final String? lead;
  final Widget? leading;
  final String label;
  final String? subtitle;
  final String? value;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      enabled: onSelected != null,
      label: [
        [?lead, label].join(' '),
        ?subtitle,
        ?value,
      ].join('，'),
      onTap: onSelected,
      excludeSemantics: true,
      child: InkWell(
        onTap: onSelected,
        child: TpFormRowLayout(
          lead: lead,
          leading: leading,
          label: label,
          subtitle: subtitle,
          value: value,
          enabled: onSelected != null,
          trailing: selected
              ? Icon(CupertinoIcons.check_mark, size: 18, color: scheme.primary)
              : null,
        ),
      ),
    );
  }
}

const _inputLabelWidth = 88.0;

class TpFormInputRow extends StatelessWidget {
  const TpFormInputRow({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.label,
    this.semanticLabel,
    this.hint = '選填',
    this.focusNode,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autocorrect = true,
    this.autofillHints,
    this.inputFormatters,
    this.onChanged,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final String label;

  final String? semanticLabel;
  final String hint;
  final FocusNode? focusNode;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final bool autocorrect;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge;
    final large = isLargeTextScale(context);
    final name = ExcludeSemantics(child: Text(label, style: style));
    final field = MergeSemantics(
      child: Semantics(
        label: semanticLabel ?? label,
        child: TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          maxLength: maxLength,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization,
          autocorrect: autocorrect,
          enableSuggestions: autocorrect,
          autofillHints: autofillHints,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          style: style,
          decoration: InputDecoration(
            hintText: hint,
            hintMaxLines: large ? 3 : 1,
            hintStyle: style?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            counterText: '',
            prefixIcon: large
                ? null
                : Padding(
                    padding: const EdgeInsets.only(
                      left: TpSpacing.s4,
                      right: TpSpacing.s3,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: _inputLabelWidth,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: 1,
                        heightFactor: 1,
                        child: name,
                      ),
                    ),
                  ),
            prefixIconConstraints: const BoxConstraints(
              minHeight: _rowMinHeight,
            ),
            contentPadding: EdgeInsets.fromLTRB(
              large ? TpSpacing.s4 : 0,
              large ? TpSpacing.s1 : 14,
              TpSpacing.s4,
              14,
            ),
          ),
        ),
      ),
    );
    if (!large) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s3,
            TpSpacing.s4,
            0,
          ),
          child: name,
        ),
        field,
      ],
    );
  }
}

/// 卡片裡的輸入列：沒有外框，[label] 同時是空白時的提示與讀屏名稱。
class TpFormTextField extends StatelessWidget {
  const TpFormTextField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.label,
    this.hint,
    this.focusNode,
    this.enabled = true,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.obscureText = false,
    this.autofocus = false,
    this.autocorrect = true,
    this.autofillHints,
    this.trailing,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final String label;

  /// 與 [label] 不同的空白提示（例如舉例）。
  final String? hint;
  final FocusNode? focusNode;
  final bool enabled;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool obscureText;
  final bool autofocus;

  /// 信箱、網址與密碼設為 false：不自動修正，也不給輸入建議。
  final bool autocorrect;
  final Iterable<String>? autofillHints;

  /// 輸入框右側的按鈕（顯示密碼）。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hint = this.hint ?? label;
    final field = ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, child) => MergeSemantics(
        child: Semantics(
          label: value.text.isEmpty && hint == label ? null : label,
          child: child,
        ),
      ),
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        minLines: minLines,
        maxLines: maxLines,
        maxLength: maxLength,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        obscureText: obscureText,
        autofocus: autofocus,
        autocorrect: autocorrect && !obscureText,
        enableSuggestions: autocorrect && !obscureText,
        autofillHints: autofillHints,
        scrollPadding: EdgeInsets.fromLTRB(20, 20, 20, maxLines == 1 ? 20 : 96),
        style: theme.textTheme.bodyLarge,
        decoration: InputDecoration(
          hintText: hint,
          hintMaxLines: 3,
          hintStyle: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          counterText: '',
          contentPadding: const EdgeInsets.symmetric(
            horizontal: TpSpacing.s4,
            vertical: 14,
          ),
        ),
      ),
    );
    if (trailing == null) return field;
    return Row(
      children: [
        Expanded(child: field),
        trailing!,
        const SizedBox(width: TpSpacing.s1),
      ],
    );
  }
}

/// 一列的共同排版；大字級時值改到名稱下方。畫面用 [TpFormRow] 等現成的列。
class TpFormRowLayout extends StatelessWidget {
  const TpFormRowLayout({
    super.key,
    this.lead,
    required this.label,
    this.subtitle,
    this.value,
    this.leading,
    this.trailing,
    this.enabled = true,
    this.emphasized = false,
    this.labelColor,
  });

  final String? lead;
  final String label;
  final String? subtitle;
  final String? value;
  final Widget? leading;
  final Widget? trailing;
  final bool enabled;
  final bool emphasized;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stacked = value != null && isLargeTextScale(context);
    final muted = theme.textTheme.bodyLarge?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              if (lead case final lead?)
                TextSpan(
                  text: '$lead ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              TextSpan(text: label),
            ],
          ),
          style: theme.textTheme.bodyLarge?.copyWith(
            color:
                labelColor ??
                (enabled ? scheme.onSurface : scheme.onSurfaceVariant),
            fontWeight: emphasized ? FontWeight.w600 : null,
          ),
        ),
        if (subtitle case final subtitle?)
          Text(
            subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        if (stacked) Text(value!, style: muted),
      ],
    );
    final sideValue = value != null && !stacked;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _rowMinHeight),
      child: Padding(
        padding: _rowPadding,
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: TpSpacing.s3),
            ],
            if (sideValue)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: names,
              )
            else
              Expanded(child: names),
            if (sideValue) ...[
              const SizedBox(width: TpSpacing.s3),
              Expanded(
                child: Text(
                  value!,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: TpSpacing.s2),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
