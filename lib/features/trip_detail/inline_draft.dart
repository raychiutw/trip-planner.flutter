/// 就地編輯還沒存好的輸入：逐欄記住值、輸入時看到的雲端內容與先後。
library;

import '../../models/field_merge.dart' show sameValue;
import 'widgets/entry_field_merge.dart' show EntryFields;

/// 一欄的輸入；[seen] 是輸入時看到的雲端內容，[turn] 越晚輸入越大。
typedef DraftField = ({Object? value, Object? seen, int turn});

/// 自己存好的內容：[cloud] 是存好後的雲端內容，[fields] 是各欄最近一次存好的輸入。
/// [serial] 是第幾次存好。
typedef SavedDraft = ({
  EntryFields cloud,
  int? version,
  int serial,
  Map<String, ({Object? value, int turn, int? version, int serial})> fields,
});

/// 雲端內容加上還沒存好的輸入。是否看過對方的內容依版本與輸入時看到的內容判斷。
class InlineDraft {
  /// [cloud] 是第 [version] 版的內容。
  const InlineDraft({
    required this.cloud,
    this.version,
    this.fields = const {},
    this.staleVersion,
    this.savedSerial = 0,
  });

  /// 目前已知最新的雲端內容。
  final EntryFields cloud;

  /// [cloud] 的版本；伺服器沒給時為 null。
  final int? version;

  /// 輸入過的欄位。
  final Map<String, DraftField> fields;

  /// 伺服器已有更新的版本，要等比這一版新的內容到了才能再送。
  final int? staleVersion;

  /// 已經算進自己第幾次存好的內容。
  final int savedSerial;

  static const _unseen = Object();

  /// 畫面上的內容。
  EntryFields get shown => {
    ...cloud,
    for (final MapEntry(:key, :value) in fields.entries) key: value.value,
  };

  bool _dirty(String f) => !sameValue(fields[f]!.value, cloud[f]);

  /// 有還沒存好的輸入。
  bool get isDirty => fields.keys.any(_dirty);

  /// 要等新版內容到了才能再送。
  bool get isStale => staleVersion != null;

  /// 輸入後對方也改了、還沒決定要用誰的欄位。
  Set<String> get conflicts => {
    for (final f in fields.keys)
      if (_dirty(f) && !sameValue(fields[f]!.seen, cloud[f])) f,
  };

  /// 輸入是寫給另一個地點的。
  bool get isForOtherPlace =>
      fields.keys.any((f) => _dirty(f) && identical(fields[f]!.seen, _unseen));

  InlineDraft _with({
    EntryFields? cloud,
    int? version,
    Map<String, DraftField>? fields,
    int? Function()? staleVersion,
    int? savedSerial,
  }) => InlineDraft(
    cloud: cloud ?? this.cloud,
    version: version ?? this.version,
    fields: fields ?? this.fields,
    staleVersion: staleVersion == null ? this.staleVersion : staleVersion(),
    savedSerial: savedSerial ?? this.savedSerial,
  );

  /// 使用者輸入 [value]。
  InlineDraft typed(String field, Object? value, int turn) {
    final before = fields[field];
    return _with(
      fields: {
        ...fields,
        field: (
          value: value,
          seen: before == null || !_dirty(field) ? cloud[field] : before.seen,
          turn: turn,
        ),
      },
    );
  }

  /// 使用者看過對方的內容後仍用自己的。
  InlineDraft accepted() => _with(
    fields: {
      for (final MapEntry(:key, :value) in fields.entries)
        key: (value: value.value, seen: cloud[key], turn: value.turn),
    },
  );

  /// 第 [sent] 版送出後被擋下；已經有更新的內容時不必再等。
  InlineDraft rejectedAsStale(int? sent) =>
      sent == version ? _with(staleVersion: () => sent) : this;

  /// 收到雲端內容；比已知的舊就不採用。沒改到的欄位跟著更新。
  InlineDraft onto(EntryFields theirs, int? theirVersion) =>
      _onto(theirs, theirVersion, const {});

  InlineDraft _onto(EntryFields theirs, int? theirVersion, Set<String> kept) {
    if ((theirVersion ?? version ?? 0) < (version ?? 0)) return this;
    final stale = staleVersion;
    return _with(
      cloud: theirs,
      version: theirVersion,
      fields: {
        for (final MapEntry(key: f, :value) in fields.entries)
          if (kept.contains(f) || sameValue(cloud[f], theirs[f]) || _dirty(f))
            f: value,
      },
      staleVersion: () =>
          stale != null && (theirVersion ?? 0) > stale ? null : stale,
    );
  }

  /// 帶到另一個地點：對那裡的內容一無所知。
  InlineDraft toOtherPlace(EntryFields theirs, int? theirVersion) =>
      InlineDraft(
        cloud: theirs,
        version: theirVersion,
        fields: {
          for (final f in fields.keys.where(_dirty))
            f: (value: fields[f]!.value, seen: _unseen, turn: fields[f]!.turn),
        },
      );

  /// 自己存好了 [saved]：較早的輸入不必再存，較晚的改以存好的內容為底。
  InlineDraft afterSaved(SavedDraft saved) {
    if (saved.serial <= savedSerial) return this;
    final left = <String, DraftField>{};
    final later = <String>{};
    for (final MapEntry(key: f, value: mine) in fields.entries) {
      final own = saved.fields[f];
      if (own == null || own.serial <= savedSerial) {
        left[f] = mine;
      } else if (own.turn < mine.turn) {
        later.add(f);
        left[f] =
            (own.version ?? 0) < (version ?? 0) &&
                sameValue(mine.seen, cloud[f])
            ? mine
            : (value: mine.value, seen: own.value, turn: mine.turn);
      }
    }
    return _with(
      fields: left,
      savedSerial: saved.serial,
    )._onto(saved.cloud, saved.version, later);
  }

  /// 這份內容存成第 [savedVersion] 版，和先前存好的 [before] 合在一起。
  SavedDraft savedAs(int? savedVersion, SavedDraft? before) {
    final version = savedVersion ?? this.version;
    final serial = (before?.serial ?? 0) + 1;
    final older = before != null && (version ?? 0) < (before.version ?? 0);
    return (
      cloud: older ? before.cloud : shown,
      version: older ? before.version : version,
      serial: serial,
      fields: {
        ...?before?.fields,
        for (final MapEntry(key: f, :value) in fields.entries)
          if (value.turn > (before?.fields[f]?.turn ?? -1))
            f: (
              value: value.value,
              turn: value.turn,
              version: version,
              serial: serial,
            ),
      },
    );
  }

  /// 和另一次沒存成的 [other] 合在一起，每欄留較晚輸入的。
  InlineDraft mergedWith(InlineDraft other) {
    final newer = (other.version ?? 0) > (version ?? 0) ? other : this;
    return newer._with(
      fields: {
        for (final f in {...fields.keys, ...other.fields.keys})
          f: switch ((fields[f], other.fields[f])) {
            (final mine?, final others?) =>
              mine.turn >= others.turn ? mine : others,
            (final mine, final others) => (mine ?? others)!,
          },
      },
    );
  }

  /// 只留還沒存好的欄位。
  InlineDraft unsavedOnly() =>
      _with(fields: {for (final f in fields.keys.where(_dirty)) f: fields[f]!});
}
