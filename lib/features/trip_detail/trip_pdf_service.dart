/// PDF generation and native print/share actions for trip print documents.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../models/day.dart';
import '../../models/entry.dart';
import '../../models/note_content.dart';
import 'trip_print_data.dart';
import '../../models/display_format.dart';

/// Print/PDF action implementation used by [TripPrintScreen].
final tripPrintActionsProvider = Provider<TripPrintActions>((ref) {
  return const PrintingTripPrintActions();
});

/// Abstracts platform print and share actions for widget tests.
abstract class TripPrintActions {
  const TripPrintActions();

  /// Opens the platform print dialog for [data].
  ///
  /// 回傳 true 表示已送出列印、false 表示使用者在列印對話框取消
  /// （`Printing.layoutPdf` 的語意）。字型下載失敗拋 [TripPdfOfflineException]。
  Future<bool> print(TripPrintData data);

  /// Builds and shares a PDF file for [data].
  ///
  /// 回傳 `Printing.sharePdf` 的結果；注意 iOS 端永遠回 true，無法偵測使用者
  /// 關閉分享選單。字型下載失敗拋 [TripPdfOfflineException]。
  Future<bool> sharePdf(TripPrintData data);
}

/// Production print/share actions backed by the `printing` package.
class PrintingTripPrintActions implements TripPrintActions {
  const PrintingTripPrintActions();

  @override
  Future<bool> print(TripPrintData data) {
    return Printing.layoutPdf(
      name: data.pdfFileName(),
      onLayout: (format) => buildTripPdf(data, pageFormat: format),
    );
  }

  @override
  Future<bool> sharePdf(TripPrintData data) async {
    final bytes = await buildTripPdf(data);
    return Printing.sharePdf(bytes: bytes, filename: data.pdfFileName());
  }
}

/// 中文字型（Noto Sans TC）需連網下載；下載失敗時拋出，讓畫面能指出「需要網路」。
class TripPdfOfflineException implements Exception {
  const TripPdfOfflineException();

  @override
  String toString() => 'TripPdfOfflineException';
}

/// Builds the PDF bytes for a trip print document.
Future<Uint8List> buildTripPdf(
  TripPrintData data, {
  PdfPageFormat pageFormat = PdfPageFormat.a4,
}) async {
  final notes = projectTripNotes(data.notes);
  final pw.Font baseFont;
  final pw.Font boldFont;
  try {
    baseFont = await PdfGoogleFonts.notoSansTCRegular();
    boldFont = await PdfGoogleFonts.notoSansTCBold();
  } on Exception {
    throw const TripPdfOfflineException();
  }
  final document = pw.Document();
  document.addPage(
    pw.MultiPage(
      pageFormat: pageFormat,
      margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 36),
      theme: pw.ThemeData.withFont(base: baseFont, bold: boldFont),
      build: (context) => [
        _PdfHeader(data: data),
        pw.SizedBox(height: 18),
        if (data.days.isEmpty)
          pw.Center(child: pw.Text('尚無行程'))
        else
          for (final (index, day) in data.days.indexed) ...[
            if (index > 0) pw.SizedBox(height: 12),
            ..._dayWidgets(day),
          ],
        if (notes.isNotEmpty) ...[
          pw.SizedBox(height: 14),
          ..._noteWidgets(notes),
        ],
      ],
    ),
  );
  return document.save();
}

class _PdfHeader extends pw.StatelessWidget {
  _PdfHeader({required this.data});

  final TripPrintData data;

  @override
  pw.Widget build(pw.Context context) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            data.displayTitle,
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
          if (data.metaLine.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(
              data.metaLine,
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
          ],
        ],
      ),
    );
  }
}

Iterable<pw.Widget> _dayWidgets(TripDay day) sync* {
  final dateLine = [
    day.date,
    day.dayOfWeek == null ? null : '（${day.dayOfWeek}）',
    day.label,
  ].whereType<String>().where((part) => part.isNotEmpty).join(' ');
  final heading = pw.Row(
    children: [
      pw.Text(
        dayLabel(day.dayNum),
        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
      ),
      if (dateLine.isNotEmpty) ...[
        pw.SizedBox(width: 8),
        pw.Text(
          dateLine,
          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
        ),
      ],
    ],
  );
  final rows = day.timeline.expand(_entryRows).toList();
  yield pw.Inseparable(
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        heading,
        pw.SizedBox(height: 6),
        if (rows.isEmpty)
          pw.Text('尚無停留點', style: const pw.TextStyle(fontSize: 10))
        else
          _dayTable(rows.take(1), closed: rows.first.endsEntry),
      ],
    ),
  );
  if (rows.length > 1) yield _dayTable(rows.skip(1), closed: true);
}

const _gridLine = pw.BorderSide(color: PdfColors.grey300, width: 0.5);

pw.Widget _dayTable(Iterable<_PdfRow> rows, {required bool closed}) {
  return pw.Table(
    border: pw.TableBorder(
      left: _gridLine,
      right: _gridLine,
      verticalInside: _gridLine,
      bottom: closed ? _gridLine : pw.BorderSide.none,
    ),
    columnWidths: const {
      0: pw.FixedColumnWidth(58),
      1: pw.FlexColumnWidth(),
      2: pw.FixedColumnWidth(92),
    },
    children: [
      for (final row in rows)
        pw.TableRow(
          decoration: row.startsEntry
              ? const pw.BoxDecoration(border: pw.Border(top: _gridLine))
              : null,
          children: [
            _cell(row.time, row),
            _cell(row.content, row),
            _cell(row.travel, row),
          ],
        ),
    ],
  );
}

typedef _PdfText = ({String text, pw.TextStyle style});

typedef _PdfRow = ({
  bool startsEntry,
  bool endsEntry,
  List<_PdfText> time,
  List<_PdfText> content,
  List<_PdfText> travel,
});

const _bodyStyle = pw.TextStyle(fontSize: 9);
const _mutedStyle = pw.TextStyle(fontSize: 9, color: PdfColors.grey700);

/// 表格的一列不能跨頁，內容過長時拆成多列。
Iterable<_PdfRow> _entryRows(TimelineEntry entry) sync* {
  final alternates = entry.alternates
      .map((poi) => poi.name ?? '')
      .where((name) => name.isNotEmpty)
      .toList();
  final contentTexts = _measure([
    (text: entry.title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
    (text: entry.description?.trim() ?? '', style: _bodyStyle),
    (text: entry.note?.trim() ?? '', style: _bodyStyle),
    if (alternates.isNotEmpty)
      (text: '備選：${alternates.join(' · ')}', style: _mutedStyle),
  ], charsPerLine: 20);
  final travelTexts = _measure([
    for (final line in formatTravelLines(entry.travel))
      (text: line, style: _bodyStyle),
  ], charsPerLine: 8);
  final fitsOneRow =
      max(_lineCount(contentTexts), _lineCount(travelTexts)) <= _maxRowLines;
  final maxLines = fitsOneRow ? _maxRowLines : _splitRowLines;
  final content = _splitRows(contentTexts, maxLines);
  final travel = _splitRows(travelTexts, maxLines);
  final rowCount = max(1, max(content.length, travel.length));
  final time = formatEntryTime(entry.startTime, entry.endTime, entry.time);
  const dash = [(text: '—', style: _bodyStyle)];
  for (var i = 0; i < rowCount; i++) {
    yield (
      startsEntry: i == 0,
      endsEntry: i == rowCount - 1,
      time: i > 0
          ? const []
          : time.isEmpty
          ? dash
          : [(text: time, style: _bodyStyle)],
      content: content.elementAtOrNull(i) ?? const [],
      travel: travel.elementAtOrNull(i) ?? (i == 0 ? dash : const []),
    );
  }
}

const _maxRowLines = 26;
const _splitRowLines = 5;

typedef _MeasuredText = ({_PdfText item, int lines});

List<_MeasuredText> _measure(
  Iterable<_PdfText> blocks, {
  required int charsPerLine,
}) {
  final result = <_MeasuredText>[];
  for (final block in blocks.where((block) => block.text.isNotEmpty)) {
    for (final paragraph in block.text.split('\n')) {
      final runes = paragraph.runes.toList();
      var start = 0;
      do {
        final end = min(start + charsPerLine * _maxRowLines, runes.length);
        final piece = String.fromCharCodes(runes, start, end);
        result.add((
          item: (text: piece.trim().isEmpty ? ' ' : piece, style: block.style),
          lines: max(1, ((end - start) / charsPerLine).ceil()),
        ));
        start = end;
      } while (start < runes.length);
    }
  }
  return result;
}

int _lineCount(List<_MeasuredText> texts) =>
    texts.fold(0, (sum, text) => sum + text.lines);

List<List<_PdfText>> _splitRows(List<_MeasuredText> texts, int maxLines) {
  final rows = <List<_PdfText>>[];
  var usedLines = maxLines;
  for (final text in texts) {
    if (usedLines + text.lines > maxLines) {
      rows.add([]);
      usedLines = 0;
    }
    rows.last.add(text.item);
    usedLines += text.lines;
  }
  return rows;
}

pw.Widget _cell(List<_PdfText> texts, _PdfRow row) {
  return pw.Padding(
    padding: pw.EdgeInsets.fromLTRB(
      6,
      row.startsEntry ? 6 : 0,
      6,
      row.endsEntry ? 6 : 0,
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final item in texts) pw.Text(item.text, style: item.style),
      ],
    ),
  );
}

/// 長文字直接交給 MultiPage 的 spanning Text，避免整張筆記卡被鎖在單頁。
Iterable<pw.Widget> _noteWidgets(List<NoteContentSection> sections) sync* {
  yield pw.Text(
    '行程筆記',
    style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
  );
  yield pw.SizedBox(height: 6);
  for (final section in sections) {
    yield pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300)),
      ),
      child: pw.Text(
        section.label,
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
      ),
    );
    for (final row in section.rows) {
      if (row.title.isNotEmpty) {
        yield pw.Text(
          row.title,
          style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
        );
      }
      yield pw.RichText(
        overflow: pw.TextOverflow.span,
        text: pw.TextSpan(
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          children: [
            for (var index = 0; index < row.details.length; index++) ...[
              if (index > 0) const pw.TextSpan(text: ' · '),
              pw.TextSpan(
                text: row.details[index].text,
                annotation:
                    row.details[index].links.length == 1 &&
                        row.details[index].links.single.label ==
                            row.details[index].value
                    ? pw.AnnotationUrl(
                        row.details[index].links.single.uri.toString(),
                      )
                    : null,
              ),
            ],
          ],
        ),
      );
      for (final field in row.details) {
        if (field.links.length == 1 &&
            field.links.single.label == field.value) {
          continue;
        }
        for (final link in field.links) {
          yield pw.RichText(
            overflow: pw.TextOverflow.span,
            text: pw.TextSpan(
              text: link.label == link.uri.toString() ? '開啟連結' : link.label,
              annotation: pw.AnnotationUrl(link.uri.toString()),
              style: const pw.TextStyle(
                fontSize: 8,
                decoration: pw.TextDecoration.underline,
              ),
            ),
          );
        }
      }
      yield pw.SizedBox(height: 6);
    }
    yield pw.SizedBox(height: 8);
  }
}
