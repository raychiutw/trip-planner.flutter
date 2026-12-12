import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/providers.dart';
import '../../models/my_bot.dart';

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
