import 'package:material_ui/material_ui.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

import '../../../ui/layout/layout.dart';
import '../../../ui/tokens.dart';
import '../widgets/stream_states.dart';
import 'filling_grid.dart';
import 'phone_library.dart';

/// A paged grid of 168 wide tiles, 16 apart and 20 between rows, that
/// asks for the next page as its end comes near.
class BoardGrid<T> extends StatelessWidget {
  const BoardGrid({
    super.key,
    required this.paging,
    required this.tile,
    required this.empty,
    required this.error,
  });

  final PagingController<int, T> paging;
  final Widget Function(T item) tile;
  final String empty;
  final Widget Function(Object error) error;

  @override
  Widget build(BuildContext context) => PagingListener<int, T>(
    controller: paging,
    builder: (context, state, fetchNextPage) {
      final items = state.items;
      if (state.error != null && items.isEmpty) return error(state.error!);
      if (items.isEmpty && state.hasNextPage) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!state.isLoading) fetchNextPage();
        });
        return const StreamLoading();
      }
      if (items.isEmpty) {
        return StreamMessage(icon: Icons.album_outlined, title: empty);
      }
      bool more(ScrollMetrics metrics) {
        // A page that failed waits for its Retry.
        if (metrics.axis == Axis.vertical &&
            metrics.extentAfter < 600 &&
            state.hasNextPage &&
            !state.isLoading &&
            state.error == null) {
          fetchNextPage();
        }
        return false;
      }

      // A window larger than what is there scrolls nothing: looked at once
      // it is laid out, and again when the window changes.
      return NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => n.depth == 0 && more(n.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => n.depth == 0 && more(n.metrics),
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: PhoneTiles.of(context)
                    ? PageEnd.padding(
                        context,
                        top: 8,
                      ).copyWith(left: 16, right: 16)
                    : PageEnd.padding(
                        context,
                        top: 12,
                      ).copyWith(left: 24, right: 24),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    Builder(
                      builder: (inside) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!inside.mounted) return;
                          more(Scrollable.of(inside).position);
                        });
                        return SliverFillingGrid(
                          count: items.length,
                          tile: (i) => tile(items[i]),
                        );
                      },
                    ),
                    if (state.error != null)
                      SliverToBoxAdapter(
                        child: _MoreFailed(onRetry: fetchNextPage),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Under a list whose next page could not be read.
class _MoreFailed extends StatelessWidget {
  const _MoreFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Semantics(
      liveRegion: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Text('Could not load the rest', style: Tokens.label),
          StreamButton(label: 'Retry', onPressed: onRetry),
        ],
      ),
    ),
  );
}

/// [BoardGrid] as rows.
class BoardRows<T> extends StatelessWidget {
  const BoardRows({
    super.key,
    required this.paging,
    required this.row,
    required this.empty,
    required this.error,
  });

  final PagingController<int, T> paging;
  final Widget Function(T item) row;
  final String empty;
  final Widget Function(Object error) error;

  @override
  Widget build(BuildContext context) => PagingListener<int, T>(
    controller: paging,
    builder: (context, state, fetchNextPage) => PagedListView<int, T>(
      state: state,
      fetchNextPage: fetchNextPage,
      padding: EdgeInsets.fromLTRB(16, 4, 16, PageEnd.of(context)),
      builderDelegate: PagedChildBuilderDelegate<T>(
        itemBuilder: (context, item, _) => row(item),
        firstPageProgressIndicatorBuilder: (_) => const StreamLoading(),
        newPageProgressIndicatorBuilder: (_) => const StreamLoading(),
        firstPageErrorIndicatorBuilder: (_, e) => error(e),
        newPageErrorIndicatorBuilder: (_, _) =>
            _MoreFailed(onRetry: fetchNextPage),
        noItemsFoundIndicatorBuilder: (_) =>
            StreamMessage(icon: Icons.album_outlined, title: empty),
      ),
    ),
  );
}
