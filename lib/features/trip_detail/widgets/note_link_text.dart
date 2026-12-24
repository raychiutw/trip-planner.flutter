import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_feedback.dart';

final _urlPattern = RegExp(r'https?://[^\s<>"「」『』（）()【】，。、；！？]+');
final _trailingPunctuation = RegExp(r"[.,;:!?']+$");

typedef _Segment = ({String text, TapGestureRecognizer? recognizer});

/// 可選取的備註文字；http(s) 網址顯示為連結，點擊以外部瀏覽器開啟。
class NoteLinkText extends StatefulWidget {
  const NoteLinkText(this.text, {super.key, this.style, this.onTap});

  final String text;
  final TextStyle? style;

  /// 點網址以外的文字；長按選取與網址不受影響。
  final VoidCallback? onTap;

  @override
  State<NoteLinkText> createState() => _NoteLinkTextState();
}

class _NoteLinkTextState extends State<NoteLinkText> {
  List<_Segment> _segments = const [];

  @override
  void initState() {
    super.initState();
    _segments = _split(widget.text);
  }

  @override
  void didUpdateWidget(NoteLinkText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _disposeRecognizers();
      _segments = _split(widget.text);
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final segment in _segments) {
      segment.recognizer?.dispose();
    }
  }

  List<_Segment> _split(String text) {
    final segments = <_Segment>[];
    var cursor = 0;
    for (final match in _urlPattern.allMatches(text)) {
      final url = match[0]!.replaceFirst(_trailingPunctuation, '');
      final uri = Uri.tryParse(url);
      if (uri == null || uri.host.isEmpty) continue;
      if (match.start > cursor) {
        segments.add((
          text: text.substring(cursor, match.start),
          recognizer: null,
        ));
      }
      segments.add((
        text: url,
        recognizer: TapGestureRecognizer()..onTap = () => _open(uri),
      ));
      cursor = match.start + url.length;
    }
    if (cursor < text.length) {
      segments.add((text: text.substring(cursor), recognizer: null));
    }
    return segments;
  }

  @override
  Widget build(BuildContext context) {
    final linkColor = Theme.of(context).colorScheme.primary;
    final linkStyle = TextStyle(
      color: linkColor,
      decoration: TextDecoration.underline,
      decorationColor: linkColor,
    );
    final content = Text.rich(
      TextSpan(
        children: [
          for (final segment in _segments)
            TextSpan(
              text: segment.text,
              style: segment.recognizer == null ? null : linkStyle,
              recognizer: segment.recognizer,
            ),
        ],
      ),
      style: widget.style,
    );
    return SelectionArea(
      child: widget.onTap == null
          ? content
          : GestureDetector(
              excludeFromSemantics: true,
              onTap: widget.onTap,
              child: content,
            ),
    );
  }

  Future<void> _open(Uri uri) async {
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('無法開啟連結');
      }
    } on Exception {
      if (mounted) {
        showAppError(context, '無法開啟連結', onRetry: () => _open(uri));
      }
    }
  }
}
