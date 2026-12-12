/// 我的 Bot 清單的資料來源：存取權杖與登入授權合成一張。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import '../../models/my_bot.dart';

/// 目前有效的存取權杖在前、登入授權在後；已撤銷、已過期與停用的由 api 排除。
final myBotsProvider = FutureProvider<List<MyBot>>((ref) async {
  final repository = ref.watch(accountRepositoryProvider);
  final (tokens, apps) = await (
    repository.fetchAccessTokens(),
    repository.fetchConnectedApps(),
  ).wait;
  return [
    for (final token in tokens) MyBot.fromAccessToken(token),
    for (final app in apps) MyBot.fromLoginAuthorization(app),
  ];
});
