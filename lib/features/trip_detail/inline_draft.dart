/// 就地編輯還沒存好的輸入：逐欄記住值、輸入時看到的雲端內容與先後。
library;

import 'dart:math';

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

/// 輸入原本寫給哪個地點，以及離開那裡時的內容。
typedef WrittenFor = ({int? poiId, String? name, InlineDraft draft});

/// 雲端內容加上還沒存好的輸入。是否看過對方的內容依版本與輸入時看到的內容判斷。
class InlineDraft {
  /// [cloud] 是第 [version] 版的內容。
  const InlineDraft({
    required this.cloud,
    this.version,
    this.fields = const {},
    this.staleVersion,
    this.savedSerial = 0,
    this.writtenFor,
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

  /// 停留點換了地點時，輸入原本寫給的地點；使用者決定存到現在的地點後為 null。
  final WrittenFor? writtenFor;

  static const _unseen = Object();

  /// 畫面上的內容。
  EntryFields get shown => {
    ...cloud,
    for (final MapEntry(:key, :value) in fields.entries) key: value.value,
  };

  bool _dirty(String f) => !sameValue(fields[f]!.value, cloud[f]);

  /// 輸入過、但現在和雲端相同的欄位，以及輸入的先後。
  Map<String, int> get settled => {
    for (final MapEntry(key: f, :value) in fields.entries)
      if (!_dirty(f)) f: value.turn,
  };

  /// 不留比 [turns] 早的輸入。
  InlineDraft withoutBefore(Map<String, int> turns) => _with(
    fields: {
      for (final MapEntry(key: f, :value) in fields.entries)
        if (value.turn >= (turns[f] ?? 0)) f: value,
    },
  );

  /// 有還沒存好的輸入。
  bool get isDirty => fields.keys.any(_dirty);

  /// 要等新版內容到了才能再送。
  bool get isStale => staleVersion != null;

  /// 輸入後對方也改了、還沒決定要用誰的欄位。
  Set<String> get conflicts => {
    for (final f in fields.keys)
      if (_dirty(f) && !sameValue(fields[f]!.seen, cloud[f])) f,
  };

  /// 還沒存好的輸入是寫給另一個地點的。
  bool get isForOtherPlace => writtenFor != null && isDirty;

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
    writtenFor: writtenFor,
  );

  /// 使用者輸入 [value]。
  InlineDraft typed(String field, Object? value, int turn) {
    final before = fields[field];
    return _with(
      fields: {
        ...fields,
        field: (
          value: value,
          seen: writtenFor != null
              ? _unseen
              : before == null || !_dirty(field)
              ? cloud[field]
              : before.seen,
          turn: turn,
        ),
      },
    );
  }

  /// 使用者看過對方的內容後仍用自己的。
  InlineDraft accepted() => InlineDraft(
    cloud: cloud,
    version: version,
    staleVersion: staleVersion,
    savedSerial: savedSerial,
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

  /// 停留點從 [from] 換成 [poiId]，那裡目前是 [there]。換回原本的地點時接著原本的
  /// 編輯，否則還沒存好的輸入要等使用者決定。
  InlineDraft movedTo(
    int? poiId,
    InlineDraft there, {
    required ({int? poiId, String? name}) from,
  }) {
    final origin =
        writtenFor ?? (poiId: from.poiId, name: from.name, draft: this);
    if (origin.poiId == poiId) {
      return origin.draft._with(
        fields: {
          for (final MapEntry(key: f, :value) in fields.entries)
            f: (
              value: value.value,
              seen: (origin.draft.fields[f]?.seen) ?? origin.draft.cloud[f],
              turn: value.turn,
            ),
        },
      );
    }
    return InlineDraft(
      cloud: there.cloud,
      version: there.version,
      savedSerial: there.savedSerial,
      fields: {
        for (final f in fields.keys.where(_dirty))
          f: (value: fields[f]!.value, seen: _unseen, turn: fields[f]!.turn),
      },
      writtenFor: origin,
    );
  }

  /// [sent] 已經存到原本的地點：只留更晚的輸入。
  InlineDraft withoutSent(InlineDraft sent) => _with(
    fields: {
      for (final MapEntry(key: f, :value) in fields.entries)
        if (value.turn > (sent.fields[f]?.turn ?? -1)) f: value,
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
    int latest(InlineDraft draft) =>
        draft.fields.values.fold(-1, (turn, f) => max(turn, f.turn));
    final newer = (other.version ?? 0) > (version ?? 0) ? other : this;
    return InlineDraft(
      cloud: newer.cloud,
      version: newer.version,
      staleVersion: newer.staleVersion,
      savedSerial: newer.savedSerial,
      writtenFor: (latest(other) > latest(this) ? other : this).writtenFor,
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
