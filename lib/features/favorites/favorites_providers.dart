/// 收藏 feature providers。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/favorites_repository.dart';
import '../../api/providers.dart';
import '../../models/poi_favorite.dart';

final favoritesRepositoryProvider = Provider<FavoritesRepository>(
  (ref) => FavoritesRepository(client: ref.watch(apiClientProvider)),
);

/// 收藏清單（SWR:stale→fresh;取消收藏後 invalidate refresh）。
final favoritesProvider = StreamProvider<List<PoiFavorite>>(
  (ref) => ref.watch(favoritesRepositoryProvider).watchFavorites(),
);

/// 收藏的多選模式；進行中時手機的分頁列讓位給底部的移除列。
final favoritesSelectingProvider =
    NotifierProvider.autoDispose<FavoritesSelecting, bool>(
      FavoritesSelecting.new,
    );

class FavoritesSelecting extends Notifier<bool> {
  @override
  bool build() => false;

  void start() => state = true;
  void finish() => state = false;
}
