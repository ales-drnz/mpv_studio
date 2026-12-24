import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Where the log is scrolled: at its end while it follows the new lines,
/// or at a line asked for.
class LogFollow {
  final scroll = ScrollController();

  /// Whether new lines keep the log at its end.
  bool following = true;
  bool _scheduled = false;
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    scroll.dispose();
  }

  /// Jumps to the newest line after the next frame, once per frame however
  /// many lines arrive in it.
  void toEnd() {
    if (!following || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _jumpToEnd(3);
    });
  }

  /// Jumps to the end of the log. The lazy list only estimates its length
  /// until the rows near the end are laid out, and a wrapped row is taller
  /// than the estimate, so the jump repeats on the next frames (up to
  /// [tries] times) until it lands on the real end and the last line sits
  /// above the card's padding, not under the edge.
  void _jumpToEnd(int tries) {
    if (_disposed || !following || !scroll.hasClients) return;
    final position = scroll.position;
    if (position.pixels >= position.maxScrollExtent) return;
    scroll.jumpTo(position.maxScrollExtent);
    if (tries > 1) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _jumpToEnd(tries - 1),
      );
    }
  }

  /// Brings [line] into view: at once among rows of one [rowHeight], else
  /// as the rows are laid out.
  void reveal(int line, {double? rowHeight}) {
    if (rowHeight == null) {
      _revealTall(line);
      return;
    }
    if (!scroll.hasClients) return;
    final p = scroll.position;
    final top = 4 + line * rowHeight;
    if (top >= p.pixels && top + rowHeight <= p.pixels + p.viewportDimension) {
      return;
    }
    scroll.jumpTo(
      (top - p.viewportDimension / 2 + rowHeight / 2).clamp(
        0,
        p.maxScrollExtent,
      ),
    );
  }

  /// Brings [line] into view among rows of any height: where a row is
  /// off the screen is known once it is laid out, so this nears it by the
  /// rows it sees, a frame at a time, up to [tries].
  void _revealTall(int line, {int tries = 12}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !scroll.hasClients) return;
      final p = scroll.position;
      final list = _rowsOf(p.context.storageContext.findRenderObject());
      final first = list?.firstChild, last = list?.lastChild;
      if (list == null || first == null || last == null) return;
      final from = list.indexOf(first), to = list.indexOf(last);
      void jump(double to) => scroll.jumpTo(to.clamp(0, p.maxScrollExtent));
      if (line >= from && line <= to) {
        var row = first;
        while (list.indexOf(row) < line) {
          row = list.childAfter(row)!;
        }
        final top = (list.childScrollOffset(row) ?? 0) + 4;
        final h = row.size.height;
        if (top < p.pixels || top + h > p.pixels + p.viewportDimension) {
          jump(top - (p.viewportDimension - h) / 2);
        }
        return;
      }
      if (tries == 0) return;
      final span =
          (list.childScrollOffset(last) ?? 0) -
          (list.childScrollOffset(first) ?? 0) +
          last.size.height;
      jump(p.pixels + (line - (from + to) / 2) * span / (to - from + 1));
      _revealTall(line, tries: tries - 1);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  static RenderSliverMultiBoxAdaptor? _rowsOf(RenderObject? at) {
    if (at is RenderSliverMultiBoxAdaptor) return at;
    RenderSliverMultiBoxAdaptor? found;
    at?.visitChildren((c) => found ??= _rowsOf(c));
    return found;
  }
}
