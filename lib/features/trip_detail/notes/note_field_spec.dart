/// 筆記五類的欄位、分組與清單文字；編輯視窗與清單都照這份畫（與 Web `noteForms.ts` 相同）。
/// key 與後端白名單 + model.toEditFields 一致。
library;

import 'package:flutter/services.dart';

import 'package:flutter/material.dart' show BuildContext, TimeOfDay;

import '../../../models/display_format.dart';
import '../../../models/note_section.dart';
import '../../../models/notes.dart';

enum NoteFieldType { text, multiline, integer, enumChoice, datetime }

class NoteFieldSpec {
  const NoteFieldSpec(
    this.key,
    this.label,
    this.type, {
    this.options = const [],
    this.defaultValue = '',
    this.name,
    this.hint,
    this.required = false,
    this.keyboardType,
    this.autofillHints,
    this.capitalization = TextCapitalization.none,
    this.autocorrect = true,
  });

  final String key;
  final String label;
  final NoteFieldType type;

  /// 離開分組也看得懂的名稱（「出發機場」）；沒給就是 [label]。
  final String? name;

  /// 空白時的提示；沒給就依 [required] 寫「必填」或「選填」。
  final String? hint;

  String get fullName => name ?? label;

  /// enumChoice 用：(value, 顯示 label)。
  final List<(String, String)> options;

  /// create 預設值（enum 用）。
  final String defaultValue;

  /// 必填（送出前需非空）。各區標一個主要識別欄位,避免建立全空 row。
  final bool required;

  /// 文字欄位的鍵盤種類（電話、Email）；null 用預設。
  final TextInputType? keyboardType;

  /// iOS／Android AutoFill 提示。
  final Iterable<String>? autofillHints;

  /// 編號類欄位（航班、訂位）用全大寫。
  final TextCapitalization capitalization;

  /// 編號、Email 這類不是自然語言的欄位要關掉自動修正。
  final bool autocorrect;
}

/// 表單的一張卡片；[title] 省略時沒有標題。
class NoteFieldGroup {
  const NoteFieldGroup(this.fields, {this.title});

  final String? title;
  final List<NoteFieldSpec> fields;
}

const Map<NoteSection, String> noteSectionTitles = {
  NoteSection.flights: '航班',
  NoteSection.lodgings: '住宿',
  NoteSection.reservations: '預訂',
  NoteSection.pretrip: '行前須知',
  NoteSection.emergency: '緊急聯絡',
};

const List<(String, String)> _reservationKinds = [
  ('restaurant', '餐廳'),
  ('experience', '體驗'),
  ('ticket', '票券'),
  ('transport', '交通'),
  ('other', '其他'),
];

const List<(String, String)> _emergencyKinds = [
  ('personal', '親友'),
  ('embassy', '駐外館處'),
  ('police', '警察'),
  ('medical', '醫療'),
  ('insurance', '保險'),
  ('hotel', '飯店'),
  ('other', '其他'),
];

const _phoneSpec = NoteFieldSpec(
  'phone',
  '電話',
  NoteFieldType.text,
  keyboardType: TextInputType.phone,
  autofillHints: [AutofillHints.telephoneNumber],
);

const _remarkGroup = NoteFieldGroup(title: '備註', [
  NoteFieldSpec('note', '備註', NoteFieldType.multiline, hint: '想記下的事'),
]);

const Map<NoteSection, List<NoteFieldGroup>> noteSectionGroups = {
  NoteSection.flights: [
    NoteFieldGroup([
      NoteFieldSpec('airline', '航空公司', NoteFieldType.text, hint: '和編號至少填一個'),
      NoteFieldSpec(
        'flight_no',
        '航班編號',
        NoteFieldType.text,
        hint: '例如 NH1863',
        capitalization: TextCapitalization.characters,
        autocorrect: false,
      ),
      NoteFieldSpec('cabin_class', '艙等', NoteFieldType.text),
    ]),
    NoteFieldGroup(title: '出發', [
      NoteFieldSpec('depart_airport', '機場', NoteFieldType.text, name: '出發機場'),
      NoteFieldSpec('depart_at', '出發', NoteFieldType.datetime, name: '出發時間'),
    ]),
    NoteFieldGroup(title: '抵達', [
      NoteFieldSpec('arrive_airport', '機場', NoteFieldType.text, name: '抵達機場'),
      NoteFieldSpec('arrive_at', '抵達', NoteFieldType.datetime, name: '抵達時間'),
    ]),
    _remarkGroup,
  ],
  NoteSection.lodgings: [
    NoteFieldGroup([
      NoteFieldSpec('name', '名稱', NoteFieldType.text, required: true),
      NoteFieldSpec('address', '地址', NoteFieldType.text),
    ]),
    NoteFieldGroup(title: '入住', [
      NoteFieldSpec('check_in_at', '入住', NoteFieldType.datetime),
    ]),
    NoteFieldGroup(title: '退房', [
      NoteFieldSpec('check_out_at', '退房', NoteFieldType.datetime),
    ]),
    NoteFieldGroup(title: '聯絡', [
      NoteFieldSpec(
        'booking_no',
        '訂房編號',
        NoteFieldType.text,
        capitalization: TextCapitalization.characters,
        autocorrect: false,
      ),
      _phoneSpec,
    ]),
    _remarkGroup,
  ],
  NoteSection.reservations: [
    NoteFieldGroup([
      NoteFieldSpec(
        'kind',
        '類型',
        NoteFieldType.enumChoice,
        options: _reservationKinds,
        defaultValue: 'restaurant',
      ),
      NoteFieldSpec('title', '名稱', NoteFieldType.text, required: true),
    ]),
    NoteFieldGroup(title: '時間', [
      NoteFieldSpec('reserved_at', '預訂', NoteFieldType.datetime, name: '預訂時間'),
    ]),
    NoteFieldGroup(title: '細節', [
      NoteFieldSpec('party_size', '人數', NoteFieldType.integer),
      NoteFieldSpec(
        'reservation_no',
        '預約編號',
        NoteFieldType.text,
        capitalization: TextCapitalization.characters,
        autocorrect: false,
      ),
      _phoneSpec,
    ]),
    _remarkGroup,
  ],
  NoteSection.pretrip: [
    NoteFieldGroup([
      NoteFieldSpec('title', '標題', NoteFieldType.text, required: true),
    ]),
    NoteFieldGroup(title: '內容', [
      NoteFieldSpec('content', '內容', NoteFieldType.multiline, hint: '寫下要準備的事'),
    ]),
  ],
  NoteSection.emergency: [
    NoteFieldGroup([
      NoteFieldSpec(
        'kind',
        '類型',
        NoteFieldType.enumChoice,
        options: _emergencyKinds,
        defaultValue: 'other',
      ),
      NoteFieldSpec('name', '名稱', NoteFieldType.text, required: true),
      NoteFieldSpec('relationship', '關係', NoteFieldType.text),
    ]),
    NoteFieldGroup(title: '聯絡方式', [
      _phoneSpec,
      NoteFieldSpec(
        'email',
        'Email',
        NoteFieldType.text,
        keyboardType: TextInputType.emailAddress,
        autofillHints: [AutofillHints.email],
        autocorrect: false,
      ),
    ]),
  ],
};

List<NoteFieldSpec> noteSectionSpecs(NoteSection section) => [
  for (final group in noteSectionGroups[section]!) ...group.fields,
];

/// 必填都有值；航班是航空公司與航班編號至少一個。
bool noteFieldsComplete(NoteSection section, Map<String, dynamic> fields) =>
    noteSectionSpecs(
      section,
    ).every((spec) => !spec.required || _text(fields, spec.key).isNotEmpty) &&
    (section != NoteSection.flights ||
        _text(fields, 'airline').isNotEmpty ||
        _text(fields, 'flight_no').isNotEmpty);

String _text(Map<String, dynamic> fields, String key) =>
    fields[key]?.toString().trim() ?? '';

typedef NoteDateTime = ({String date, String time});

/// 後端字串拆成日期與時間；只填其中一個時另一個是空字串。
NoteDateTime splitNoteDateTime(String value) {
  final match = RegExp(
    r'^(\d{4}-\d{2}-\d{2})?(?:[T ]?(\d{1,2}:\d{2}).*)?$',
  ).firstMatch(value.trim());
  if (match == null) return (date: value.trim(), time: '');
  return (date: match[1] ?? '', time: match[2]?.padLeft(5, '0') ?? '');
}

String joinNoteDateTime(NoteDateTime value) =>
    [value.date, value.time].where((part) => part.isNotEmpty).join('T');

TimeOfDay? noteTimeOfDay(String time) {
  final parts = time.split(':').map(int.tryParse).toList();
  return parts.length == 2 && parts[0] != null && parts[1] != null
      ? TimeOfDay(hour: parts[0]!, minute: parts[1]!)
      : null;
}

/// 清單用的短日期與時間，例如 `7/1 08:20`；12／24 小時制跟隨系統。
String _shortDateTime(BuildContext context, String value) {
  final (:date, :time) = splitNoteDateTime(value);
  return [
    formatMonthDay(date) ?? date,
    noteTimeOfDay(time)?.format(context) ?? time,
  ].where((part) => part.isNotEmpty).join(' ');
}

String _join(List<String> parts) =>
    parts.where((part) => part.isNotEmpty).join(' · ');

String _optionLabel(NoteSection section, Map<String, dynamic> fields) {
  final spec = noteSectionSpecs(section).firstWhere((s) => s.key == 'kind');
  final value = _text(fields, 'kind');
  return spec.options.where((o) => o.$1 == value).firstOrNull?.$2 ?? value;
}

String _noteTitle(NoteSection section, Map<String, dynamic> fields) =>
    switch (section) {
      NoteSection.flights =>
        _text(fields, 'flight_no').isNotEmpty
            ? _text(fields, 'flight_no')
            : _text(fields, 'airline'),
      NoteSection.lodgings || NoteSection.emergency => _text(fields, 'name'),
      NoteSection.reservations || NoteSection.pretrip => _text(fields, 'title'),
    };

/// 這一列叫什麼；清單、總覽與刪除確認共用。
String noteRowName(NoteSection section, NoteRow row) {
  final title = _noteTitle(section, row.fields);
  return title.isEmpty ? '未命名${noteSectionTitles[section]}' : title;
}

/// 清單第二行。
String noteRowDetail(BuildContext context, NoteSection section, NoteRow row) {
  final fields = row.fields;
  switch (section) {
    case NoteSection.flights:
      final departure = _shortDateTime(context, _text(fields, 'depart_at'));
      return _join([
        if (departure.isNotEmpty) '$departure 出發',
        _text(fields, 'cabin_class'),
      ]);
    case NoteSection.lodgings:
      return _stay(
        splitNoteDateTime(_text(fields, 'check_in_at')).date,
        splitNoteDateTime(_text(fields, 'check_out_at')).date,
      );
    case NoteSection.reservations:
      final time = _shortDateTime(context, _text(fields, 'reserved_at'));
      final people = int.tryParse(_text(fields, 'party_size')) ?? 0;
      return _join([
        time.isEmpty ? _optionLabel(section, fields) : time,
        if (people > 0) '$people 人',
        _text(fields, 'note'),
      ]);
    case NoteSection.pretrip:
      return _text(fields, 'content');
    case NoteSection.emergency:
      return _join([_optionLabel(section, fields), _text(fields, 'phone')]);
  }
}

String _stay(String from, String to) {
  String short(String date) => formatMonthDay(date) ?? date;
  if (from.isEmpty) return to.isEmpty ? '' : '${short(to)} 退房';
  if (to.isEmpty) return '${short(from)} 入住';
  final start = DateTime.tryParse('${from}T00:00Z');
  final end = DateTime.tryParse('${to}T00:00Z');
  final nights = start == null || end == null
      ? 0
      : end.difference(start).inDays;
  return _join(['${short(from)} – ${short(to)}', if (nights > 0) '$nights 晚']);
}

/// 檢視成員沒有表單可以點開，清單直接列出有填的欄位。
List<String> noteFilledLines(
  BuildContext context,
  NoteSection section,
  NoteRow row,
) {
  final title = _noteTitle(section, row.fields);
  return [
    for (final spec in noteSectionSpecs(section))
      if (_text(row.fields, spec.key) case final value
          when value.isNotEmpty &&
              value != title &&
              !(spec.type == NoteFieldType.integer && value == '0'))
        '${spec.fullName}：${switch (spec.type) {
          NoteFieldType.datetime => _shortDateTime(context, value),
          NoteFieldType.enumChoice => _optionLabel(section, row.fields),
          _ => value,
        }}',
  ];
}
