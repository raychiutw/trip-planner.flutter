import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';
import 'package:tripline/features/trip_detail/trip_pdf_service.dart';
import 'package:tripline/features/trip_detail/trip_print_data.dart';
import 'package:tripline/models/day.dart';
import 'package:tripline/models/entry.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/notes.dart';
import 'package:tripline/models/share.dart';

import '../../fixtures/note_content_fixture.dart';

/// 第三方公開 cache seam：使用 production 同一份字型，且不產生清理 timer。
class _FontCache extends PdfBaseCache {
  final fonts = <String, Uint8List>{
    for (final weight in ['Regular', 'Bold'])
      'NotoSansTC-$weight': File(
        'test/fixtures/fonts/noto-sans-tc/NotoSansTC-$weight.ttf',
      ).readAsBytesSync(),
  };
  @override
  Future<bool> contains(String key) async => true;
  @override
  Future<Uint8List?> get(String key) async =>
      fonts[key] ?? (throw StateError('未預期字型：$key'));
  @override
  Future<void> add(String key, Uint8List bytes) async => fonts[key] = bytes;
  @override
  Future<void> remove(String key) async => fonts.remove(key);
  @override
  Future<void> clear() async => fonts.clear();
}

Future<Map<String, dynamic>> readPdf(TripPrintData data, String name) async {
  final file = File('build/test-artifacts/notes/$name.pdf');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(await buildTripPdf(data));
  if (Platform.isMacOS) {
    final result = await Process.run('xcrun', [
      'swift',
      'test/support/read_pdf.swift',
      file.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }
  // Ubuntu CI 使用真正 PDF 解析器，不以文字外觀推論是否存在 link annotation。
  final text = await Process.run('pdftotext', [
    '-enc',
    'UTF-8',
    file.path,
    '-',
  ]);
  expect(text.exitCode, 0, reason: '${text.stderr}');
  final urls = await Process.run('pdfinfo', ['-url', file.path]);
  expect(urls.exitCode, 0, reason: '${urls.stderr}');
  return {
    'pages': (text.stdout as String)
        .split('\f')
        .where((page) => page.trim().isNotEmpty)
        .toList(),
    'links': RegExp(r'^\s*\d+\s+Annotation\s+(.*)$', multiLine: true)
        .allMatches(urls.stdout as String)
        .map((match) => match.group(1)!.trim())
        .toList(),
  };
}

TimelineEntry stop(int id, String title, {String? note, String? travelDesc}) =>
    TimelineEntry(
      id: id,
      sortOrder: id,
      title: title,
      note: note,
      version: 1,
      travel: travelDesc == null
          ? null
          : Travel(type: 'driving', min: 18, desc: travelDesc),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PdfBaseCache original;
  setUp(() {
    original = PdfBaseCache.defaultCache;
    PdfBaseCache.defaultCache = _FontCache();
  });
  tearDown(() {
    PdfBaseCache.defaultCache = original;
  });

  test('真實 PDF 保留五區文字與航班艙等', () async {
    final document = await readPdf(
      const TripPrintData(
        trip: Trip(id: 'trip-1', name: '筆記驗收'),
        days: [],
        notes: noteContentFixture,
      ),
      'full',
    );
    final text = (document['pages'] as List).join('\n');
    expect(
      document['links'],
      containsAll([
        'tel:+886912345678',
        'mailto:family@example.com',
        'https://example.com/travel',
      ]),
    );
    var cursor = 0;
    for (final value in noteContentExpectedOrder) {
      final next = text.indexOf(value, cursor);
      expect(next, greaterThanOrEqualTo(0), reason: '缺少或順序錯誤：$value');
      cursor = next + value.length;
    }
    expect(text, isNot(contains('0 位')));
    final empty = await readPdf(
      const TripPrintData(
        trip: Trip(id: 'trip-1', name: '空白筆記驗收'),
        days: [],
        notes: emptyNoteContentFixture,
      ),
      'empty',
    );
    expect((empty['pages'] as List).join('\n'), isNot(contains('行程筆記')));
  });
  test('真實 PDF 的長中文筆記可跨頁且不遺漏尾段', () async {
    final paragraphs = List.generate(
      90,
      (index) => '第${index + 1}段：旅途中請攜帶護照與雨具，確認交通時間並保留緊急聯絡資料。',
    );
    final document = await readPdf(
      TripPrintData(
        trip: const Trip(id: 'trip-1', name: '長中文驗收'),
        days: [],
        notes: TripNotes(
          pretripNotes: [
            TripPretripNote(
              id: 1,
              sortOrder: 0,
              version: 0,
              title: '長篇行前須知',
              content: '${paragraphs.join("\n")}\n最後一段驗收完成',
            ),
          ],
        ),
      ),
      'long',
    );
    final pages = document['pages'] as List;
    expect(pages.length, greaterThan(1));
    final text = pages.join('\n');
    for (final paragraph in paragraphs) {
      expect(text, contains(paragraph));
    }
    expect(pages.last, contains('最後一段驗收完成'));
  });
  test('真實 PDF 的多個具名與參考連結保留文字及真正annotation', () async {
    const content =
        '[入境文件](https://example.com/a_(b)?x=1&y=2) [參考文件][guide] [拒絕帳密](https://user:pass@example.com/private) [](https://example.com/empty) [   ](https://example.com/blank)\n\n[guide]: https://example.com/guide';
    final document = await readPdf(
      const TripPrintData(
        trip: Trip(id: 'trip-1', name: '連結驗收'),
        days: [],
        notes: TripNotes(
          pretripNotes: [
            TripPretripNote(id: 1, sortOrder: 0, version: 0, content: content),
          ],
        ),
      ),
      'named-links',
    );
    final text = (document['pages'] as List).join('\n');
    expect(text, contains('入境文件'));
    expect(text, contains('參考文件'));
    expect(text, contains('拒絕帳密'));
    expect(text, contains('開啟連結'));
    expect(
      document['links'],
      unorderedEquals([
        'https://example.com/a_(b)?x=1&y=2',
        'https://example.com/guide',
        'https://example.com/empty',
        'https://example.com/blank',
      ]),
    );
  });
  test('公開分享的真實 PDF 僅包含授權視圖', () async {
    final document = await readPdf(
      TripPrintData.fromPublicShare(
        const PublicTripShare(name: '公開旅行', notes: publicNoteFixture),
      ),
      'public',
    );
    final text = (document['pages'] as List).join('\n');
    expect(text, contains('PUBLIC-BR112'));
    expect(text, contains('公開提醒'));
    expect(text, isNot(contains('PRIVATE-SECRET-385')));
    expect(text, isNot(contains('緊急聯絡')));
    expect(text, isNot(contains('住宿')));
  });

  test('最後一天剛好填滿一頁時，不多出空白頁', () async {
    final counts = <int>[];
    for (var count = 18; count <= 26; count++) {
      final bytes = await buildTripPdf(
        TripPrintData(
          trip: const Trip(id: 'pdf-tail', name: '尾頁'),
          days: [
            TripDay(
              id: 1,
              dayNum: 1,
              version: 1,
              timeline: [
                for (var i = 1; i <= count; i++)
                  TimelineEntry(
                    id: i,
                    sortOrder: i,
                    title: '停留點$i',
                    version: 1,
                  ),
              ],
            ),
          ],
          notes: const TripNotes(),
        ),
      );
      final pages = RegExp(
        r'/Type\s*/Page\b',
      ).allMatches(latin1.decode(bytes)).length;
      counts.add(pages);
    }
    expect(counts, [1, 1, 1, 1, 1, 2, 2, 2, 2]);
  });

  test('當天標題與第一個停留點留在同一頁', () async {
    for (final count in [14, 15, 16, 17]) {
      final document = await readPdf(
        TripPrintData(
          trip: const Trip(id: 'pdf-heading', name: '標題驗收'),
          days: [
            TripDay(
              id: 1,
              dayNum: 1,
              version: 1,
              timeline: [for (var i = 1; i <= count; i++) stop(i, '前一天$i')],
            ),
            TripDay(
              id: 2,
              dayNum: 2,
              version: 1,
              label: '第二天標題',
              timeline: [stop(99, '第二天首站', travelDesc: '月台' * 100)],
            ),
          ],
          notes: const TripNotes(),
        ),
        'heading-$count',
      );
      final page = (document['pages'] as List).singleWhere(
        (page) => (page as String).contains('第二天標題'),
      );
      expect(page, contains('第二天首站'), reason: '前一天 $count 個停留點');
    }
  });

  test('單一停留點的內容超過一頁時，跨頁完整輸出', () async {
    final lines = [for (var i = 1; i <= 120; i++) '備註第$i行結束'];
    final document = await readPdf(
      TripPrintData(
        trip: const Trip(id: 'pdf-long', name: '長備註驗收'),
        days: [
          TripDay(
            id: 1,
            dayNum: 1,
            version: 1,
            timeline: [
              stop(1, '首站', note: lines.join('\n'), travelDesc: '班次\n' * 60),
              stop(2, '次站', note: '${'連續文字' * 900}全文結尾'),
              stop(3, '末站'),
            ],
          ),
        ],
        notes: const TripNotes(),
      ),
      'long-stop',
    );
    final pages = document['pages'] as List;
    final text = pages.join('\n').replaceAll(RegExp(r'\s'), '');
    expect(pages.length, inInclusiveRange(4, 7));
    for (final line in lines) {
      expect(line.allMatches(text), hasLength(1), reason: line);
    }
    expect('班次'.allMatches(text), hasLength(60));
    expect('連續文字'.allMatches(text), hasLength(900));
    expect(text, contains('全文結尾'));
    expect(text, contains('末站'));
  });

  test('真實 PDF 顯示完整交通說明，不輸出舊回應的每日住宿', () async {
    final description = '${'特急列車月台' * 15}${'Platform' * 12}說明結尾';
    final document = await readPdf(
      TripPrintData(
        trip: const Trip(id: 'trip-1', name: '交通說明驗收'),
        days: [
          TripDay(
            id: 1,
            dayNum: 1,
            version: 1,
            timeline: [
              for (var index = 0; index < 6; index++)
                TimelineEntry(
                  id: index,
                  sortOrder: index,
                  title: '停留點$index',
                  version: 1,
                  travel: Travel(type: 'driving', min: 18, desc: description),
                ),
            ],
          ),
          TripDay.fromJson(const {
            'id': 2,
            'dayNum': 2,
            'version': 1,
            'hotel': {'id': 9, 'name': '海濱飯店', 'checkout': '11:00'},
          }),
        ],
        notes: const TripNotes(),
      ),
      'travel-description',
    );
    final text = (document['pages'] as List)
        .join('\n')
        .replaceAll(RegExp(r'\s'), '');
    expect(description.allMatches(text), hasLength(6));
    expect(text, contains('停留點5'));
    expect(text, contains('尚無停留點'));
    expect(text, isNot(contains('海濱飯店')));
    expect(text, isNot(contains('住宿')));
  });
}
