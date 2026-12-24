import 'package:flutter/material.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

import '../../../ui/layout/layout.dart';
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
      return NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 600 &&
              state.hasNextPage &&
              !state.isLoading) {
            fetchNextPage();
          }
          return false;
        },
        child: SingleChildScrollView(
          padding: PhoneTiles.of(context)
              ? PageEnd.padding(context, top: 8).copyWith(left: 16, right: 16)
              : PageEnd.padding(context, top: 12).copyWith(left: 24, right: 24),
          child: FillingGrid(children: [for (final i in items) tile(i)]),
        ),
      );
    },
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
        noItemsFoundIndicatorBuilder: (_) =>
            StreamMessage(icon: Icons.album_outlined, title: empty),
      ),
    ),
  );
}
