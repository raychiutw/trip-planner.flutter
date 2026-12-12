/// 「接上新的 Bot」流程的設定草稿：依「誰會使用」帶預設，重新建立時帶入原設定。
library;

import 'package:flutter/foundation.dart';

import '../../../models/access_token.dart';

/// 第一步選的工具：MuseBot 與其他只能填 header 的工具走存取權杖，Claude 走 OAuth。
enum ConnectTool { museBot, claude, headerTool }

/// 誰會使用這組存取權杖。
enum ConnectAudience { self, group }

/// 到期日的預設選項（天）。
const List<int> kConnectExpiryPresets = [7, 30, 60, 90];

class BotConnectDraft extends ChangeNotifier {
  BotConnectDraft();

  factory BotConnectDraft.fromToken(AccessToken token, {DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());
    final created = DateTime.tryParse(token.createdAt);
    final expires = DateTime.tryParse(token.expiresAt);
    final lifetime = created == null || expires == null
        ? kAccessTokenDefaultExpiryDays
        : (expires.difference(created).inHours / 24).round().clamp(
            1,
            kAccessTokenMaxExpiryDays,
          );
    final readOnly = !token.scopes.any(isWriteAccessScope);
    return BotConnectDraft()
      .._tool = ConnectTool.museBot
      .._audience = readOnly && !token.tripRange.isAll
          ? ConnectAudience.group
          : ConnectAudience.self
      .._scopes.addAll(token.scopes)
      .._tripIds = token.tripRange.isAll ? null : [...token.tripRange.tripIds]
      .._name = token.name
      .._expiresInDays = lifetime
      .._customExpiry = kConnectExpiryPresets.contains(lifetime)
          ? null
          : today.add(Duration(days: lifetime));
  }

  ConnectTool? _tool;
  ConnectAudience? _audience;
  final Set<String> _scopes = {...kDefaultAccessScopes};
  List<String>? _tripIds;
  String _name = '';
  int _expiresInDays = kAccessTokenDefaultExpiryDays;
  DateTime? _customExpiry;
  bool _touched = false;

  ConnectTool? get tool => _tool;
  ConnectAudience? get audience => _audience;
  Set<String> get scopes => Set.unmodifiable(_scopes);
  String get name => _name;
  int get expiresInDays => _expiresInDays;
  DateTime? get customExpiry => _customExpiry;

  /// 使用者在這次流程裡做過選擇或輸入（離開前要確認）。
  bool get touched => _touched;

  TripRange get tripRange => _tripIds == null
      ? const TripRange.all()
      : TripRange.selected(List.unmodifiable(_tripIds!));

  List<String> get orderedScopes => [
    ...kAccessScopes.where(_scopes.contains),
    ..._scopes.where((scope) => !kAccessScopes.contains(scope)),
  ];

  bool get hasWriteScope => _scopes.any(isWriteAccessScope);
  bool get canLeaveScopes => _scopes.isNotEmpty;
  bool get canLeaveTripRange => _tripIds == null || _tripIds!.isNotEmpty;
  bool get canSubmit => _name.trim().isNotEmpty;

  void chooseTool(ConnectTool tool) {
    _tool = tool;
    notifyListeners();
  }

  void chooseAudience(ConnectAudience audience) {
    _touched = true;
    if (_audience != audience) {
      _audience = audience;
      _scopes
        ..clear()
        ..addAll(switch (audience) {
          ConnectAudience.self => const ['trips:read', 'trips:write'],
          ConnectAudience.group => const ['trips:read'],
        });
      _tripIds = audience == ConnectAudience.group ? [] : null;
    }
    notifyListeners();
  }

  void setScope(String scope, bool enabled) {
    _touched = true;
    enabled ? _scopes.add(scope) : _scopes.remove(scope);
    notifyListeners();
  }

  void chooseAllTrips() {
    _touched = true;
    _tripIds = null;
    notifyListeners();
  }

  void chooseSelectedTrips() {
    _touched = true;
    _tripIds ??= [];
    notifyListeners();
  }

  void toggleTrip(String tripId) {
    _touched = true;
    final ids = _tripIds ??= [];
    if (!ids.remove(tripId)) ids.add(tripId);
    notifyListeners();
  }

  void setName(String name) {
    if (name == _name) return;
    _touched = true;
    _name = name;
    notifyListeners();
  }

  void chooseExpiryPreset(int days) {
    _touched = true;
    _expiresInDays = days;
    _customExpiry = null;
    notifyListeners();
  }

  void chooseCustomExpiry(DateTime date, {DateTime? now}) {
    _touched = true;
    final day = _dateOnly(date);
    _customExpiry = day;
    _expiresInDays = day
        .difference(_dateOnly(now ?? DateTime.now()))
        .inDays
        .clamp(1, kAccessTokenMaxExpiryDays);
    notifyListeners();
  }
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);
