import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dukaapp/core/providers.dart';
import 'package:dukaapp/features/stock/data/datasources/stock_remote_datasource.dart';
import 'package:dukaapp/features/stock/data/repositories/stock_repository.dart';
import 'package:dukaapp/features/stock/data/models/stock_models.dart';
import 'package:dukaapp/shared/providers/filter_provider.dart';

// ── Providers ────────────────────────────────────────────────────────────────

final stockRemoteDatasourceProvider = Provider<StockRemoteDatasource>((ref) {
  return StockRemoteDatasource(ref.watch(apiClientProvider));
});

final stockRepositoryProvider = Provider<StockRepository>((ref) {
  return StockRepository(
    ref.watch(stockRemoteDatasourceProvider),
    ref.watch(databaseServiceProvider),
  );
});

/// Main stock provider — AsyncNotifier with offline-first loading.
final stockProvider =
    AsyncNotifierProvider<StockNotifier, StockState>(StockNotifier.new);

class StockNotifier extends AsyncNotifier<StockState> {
  @override
  Future<StockState> build() => _load();

  Future<StockState> _load() {
    final repo = ref.read(stockRepositoryProvider);
    return repo.loadOfflineFirst(
      onUpdate: (fresh) {
        if (state.hasValue) state = AsyncData(fresh);
      },
    );
  }

  Future<void> refresh() async {
    // Offline / failed refresh: keep the stock that is on screen (and cached),
    // so selling can go on without a connection.
    final previous = state;
    if (!previous.hasValue) state = const AsyncLoading();
    final filter = ref.read(filterProvider);
    // Only apply date filter when it's not "all time" (avoid unnecessary filtering on first load)
    final from = filter.key == 'all_time' ? null : filter.from;
    final to   = filter.key == 'all_time' ? null : filter.to;
    final next = await AsyncValue.guard(
      () => ref.read(stockRepositoryProvider).refresh(from: from, to: to),
    );
    state = (next.hasError && previous.hasValue) ? previous : next;
  }
}
