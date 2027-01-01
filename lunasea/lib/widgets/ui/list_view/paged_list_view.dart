import 'package:flutter/material.dart';
import 'package:lunasea/core.dart';

/// The pages of a list that are there so far, and the key of the next one. The
/// screen gets each page itself and hands it in.
class LunaPagingController<T> extends ValueNotifier<PagingState<int, T>> {
  LunaPagingController({required this.firstPageKey})
      : _next = firstPageKey,
        super(PagingState<int, T>());

  final int firstPageKey;
  int _next;

  void _request(void Function(int) listener) {
    if (value.isLoading || !value.hasNextPage) return;
    value = value.copyWith(isLoading: true, error: null);
    listener(_next);
  }

  void appendPage(List<T> items, int next) {
    _add(items, more: true);
    _next = next;
  }

  void appendLastPage(List<T> items) => _add(items, more: false);

  void _add(List<T> items, {required bool more}) => value = value.copyWith(
        pages: [...?value.pages, items],
        keys: [...?value.keys, _next],
        hasNextPage: more,
        isLoading: false,
      );

  set error(Object error) =>
      value = value.copyWith(error: error, isLoading: false);

  void refresh() {
    _next = firstPageKey;
    value = PagingState<int, T>();
  }
}

class LunaPagedListView<T> extends StatefulWidget {
  final GlobalKey<RefreshIndicatorState> refreshKey;
  final LunaPagingController<T> pagingController;
  final ScrollController scrollController;
  final void Function(int) listener;
  final Widget Function(BuildContext, T, int) itemBuilder;
  final double? itemExtent;
  final EdgeInsetsGeometry? padding;
  final String noItemsFoundMessage;
  final Function? onRefresh;

  const LunaPagedListView({
    super.key,
    required this.refreshKey,
    required this.pagingController,
    required this.listener,
    required this.itemBuilder,
    required this.noItemsFoundMessage,
    required this.scrollController,
    this.onRefresh,
    this.itemExtent,
    this.padding,
  });

  @override
  State<StatefulWidget> createState() => _State<T>();
}

class _State<T> extends State<LunaPagedListView<T>> {
  @override
  Widget build(BuildContext context) {
    return LunaRefreshIndicator(
      key: widget.refreshKey,
      context: context,
      onRefresh: () => Future.sync(() {
        widget.onRefresh?.call();
        widget.pagingController.refresh();
      }),
      child: Scrollbar(
        controller: widget.scrollController,
        interactive: true,
        child: ValueListenableBuilder(
          valueListenable: widget.pagingController,
          builder: (context, state, _) => _list(context, state),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, PagingState<int, T> state) {
    return PagedListView<int, T>(
      state: state,
      fetchNextPage: () => widget.pagingController._request(widget.listener),
      scrollController: widget.scrollController,
      itemExtent: widget.itemExtent,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      builderDelegate: PagedChildBuilderDelegate<T>(
        itemBuilder: widget.itemBuilder,
        firstPageErrorIndicatorBuilder: (context) => LunaMessage.error(
            onTap: () => Future.sync(() => widget.pagingController.refresh())),
        firstPageProgressIndicatorBuilder: (context) => const LunaLoader(),
        newPageProgressIndicatorBuilder: (context) => Padding(
          child: Container(
            alignment: Alignment.center,
            height: 48.0,
            child: const LunaLoader(size: 16.0, useSafeArea: false),
          ),
          padding: const EdgeInsets.only(bottom: 0.0),
        ),
        newPageErrorIndicatorBuilder: (context) => const LunaIconButton(
          icon: Icons.error_rounded,
          color: LunaColours.red,
        ),
        noMoreItemsIndicatorBuilder: (context) => const LunaIconButton(
          icon: Icons.check_rounded,
          color: LunaColours.accent,
        ),
        noItemsFoundIndicatorBuilder: (context) => LunaMessage(
          text: widget.noItemsFoundMessage,
          buttonText: 'lunasea.Refresh'.tr(),
          onTap: () => Future.sync(() => widget.pagingController.refresh()),
        ),
      ),
      padding: widget.padding ??
          MediaQuery.of(context)
              .padding
              .copyWith(bottom: LunaUI.MARGIN_H_DEFAULT_V_HALF.bottom)
              .add(EdgeInsets.only(top: LunaUI.MARGIN_H_DEFAULT_V_HALF.top)),
      physics: const AlwaysScrollableScrollPhysics(),
    );
  }
}
