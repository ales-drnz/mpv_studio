import 'package:material_ui/material_ui.dart';

import '../../../ui/glyphs.dart';
import '../../../ui/studio_icon.dart';
import '../../../ui/tokens.dart';
import '../../../ui/widgets/controls.dart';
import '../../../ui/widgets/controls/board_rows.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/section_header.dart';
import '../http_options.dart';
import 'choice_row.dart';
import 'stream_row.dart';

/// Edits [HttpOptions]: a user agent, a list of request headers and a
/// chunk size. Reports every edit through [onChanged]; starts from
/// [initial].
class HttpOptionsPanel extends StatefulWidget {
  const HttpOptionsPanel({
    super.key,
    required this.initial,
    required this.onChanged,
    this.globalUserAgent = false,
    this.board = false,
  });

  /// The Lab board's layout: the names in a column on the left, no
  /// header, no card of its own (the board puts it in one).
  final bool board;

  final HttpOptions initial;
  final ValueChanged<HttpOptions> onChanged;

  /// Whether Settings, Network sets a user agent for every stream (the one
  /// used when this one is empty).
  final bool globalUserAgent;

  @override
  State<HttpOptionsPanel> createState() => _HttpOptionsPanelState();
}

class _HeaderRow {
  _HeaderRow([HttpHeader? h])
    : name = TextEditingController(text: h?.name ?? ''),
      value = TextEditingController(text: h?.value ?? '');

  final TextEditingController name;
  final TextEditingController value;

  HttpHeader get header => HttpHeader(name.text, value.text);

  void dispose() {
    name.dispose();
    value.dispose();
  }
}

class _HttpOptionsPanelState extends State<HttpOptionsPanel> {
  late final _userAgent = TextEditingController(text: widget.initial.userAgent);
  late final List<_HeaderRow> _rows = [
    for (final h in widget.initial.headers) _HeaderRow(h),
  ];
  late int? _chunkSize = widget.initial.chunkSize;
  late bool _reconnect = widget.initial.reconnect;
  late bool _failFast = widget.initial.failFast;

  @override
  void dispose() {
    _userAgent.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _emit() => widget.onChanged(
    HttpOptions(
      headers: [for (final r in _rows) r.header],
      userAgent: _userAgent.text,
      chunkSize: _chunkSize,
      reconnect: _reconnect,
      failFast: _failFast,
    ),
  );

  void _addRow() {
    setState(() => _rows.add(_HeaderRow()));
    _emit();
  }

  void _removeRow(int i) {
    final row = _rows.removeAt(i);
    setState(() {});
    // After the frame, so the removed fields detach before their
    // controllers go.
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.board) return _board();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('HTTP options'),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Tokens.s16,
            vertical: Tokens.s4,
          ),
          decoration: ShapeDecoration(
            color: Tokens.surface,
            shape: Tokens.shape(Tokens.rLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingTile(
                title: 'User agent',
                description:
                    'For this URL only; the rest is in Settings, Network.',
                below: AppTextField(
                  controller: _userAgent,
                  onChanged: (_) => _emit(),
                  label: 'User agent',
                  autocorrect: false,
                  enableSuggestions: false,
                  monospace: true,
                  hint: widget.globalUserAgent
                      ? 'Default (Settings, Network)'
                      : 'Default (libmpv)',
                ),
              ),
              SettingTile(
                title: 'Headers',
                below: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _rows.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Tokens.s8),
                        child: _headerRow(i),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _addRow,
                        icon: const StudioIcon(Icons.add_rounded, size: 20),
                        label: const Text('Add header'),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Tokens.s16),
                child: ChoiceRow<int?>(
                  label: 'Chunk size',
                  description:
                      'Range requests, for servers that throttle one long one.',
                  selected: _chunkSize,
                  choices: [
                    for (final size in [null, ...HttpOptions.chunkSizes])
                      Choice(
                        size,
                        size == null ? 'Off' : formatChunkSize(size),
                      ),
                  ],
                  onSelected: (size) {
                    setState(() => _chunkSize = size);
                    _emit();
                  },
                ),
              ),
              SwitchRow(
                label: 'Reconnect a live stream',
                subtitle: 'Reopens a radio when it drops. Live streams only.',
                value: _reconnect,
                onChanged: (v) {
                  setState(() => _reconnect = v);
                  _emit();
                },
              ),
              SwitchRow(
                label: 'Fail fast',
                subtitle:
                    'Gives up at once on an unreachable server. Only with '
                    'Reconnect after a lost connection off in Settings.',
                value: _failFast,
                onChanged: (v) {
                  setState(() => _failFast = v);
                  _emit();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---- the Lab board's layout ------------------------------------------

  Widget _boardRow(String name, Widget value, {bool top = false}) => Row(
    crossAxisAlignment: top
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.center,
    children: [
      SizedBox(
        width: 120,
        child: Padding(
          padding: EdgeInsets.only(top: top ? 10 : 0),
          child: Text(
            name,
            style: Tokens.body.copyWith(fontSize: 13, color: Tokens.fgDim),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(child: value),
    ],
  );

  Widget _boardSwitch(
    String name,
    bool value,
    ValueChanged<bool> onChanged, {
    String? hint,
  }) {
    final shape = Tokens.shape(8);
    return _boardRow(
      name,
      Row(
        children: [
          Semantics(
            toggled: value,
            label: name,
            excludeSemantics: true,
            onTap: () => onChanged(!value),
            child: FocusRing(
              child: Material(
                type: MaterialType.transparency,
                shape: shape,
                child: InkWell(
                  onTap: () => onChanged(!value),
                  customBorder: shape,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: BoardSwitch(value: value),
                  ),
                ),
              ),
            ),
          ),
          if (hint != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hint,
                maxLines: 2,
                style: Tokens.body.copyWith(
                  fontSize: 12,
                  color: Tokens.fgFaint,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _board() {
    final hint = Tokens.body.copyWith(fontSize: 12, color: Tokens.fgFaint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        _boardRow(
          'User agent',
          AppTextField(
            controller: _userAgent,
            onChanged: (_) => _emit(),
            label: 'User agent',
            autocorrect: false,
            enableSuggestions: false,
            monospace: true,
            hint: widget.globalUserAgent
                ? 'Default (Settings, Network)'
                : 'Default (libmpv)',
          ),
        ),
        _boardRow(
          'Headers',
          top: true,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              for (var i = 0; i < _rows.length; i++) _headerRow(i),
              Align(
                alignment: Alignment.centerLeft,
                child: BoardTextButton(
                  label: 'Add a header',
                  glyph: Glyphs.plus,
                  onTap: _addRow,
                ),
              ),
            ],
          ),
        ),
        _boardRow(
          'Chunk size',
          Row(
            spacing: 10,
            children: [
              SizedBox(
                width: 132,
                child: BoardDropdown<int>(
                  label: 'Chunk size',
                  value: _chunkSize ?? 0,
                  choices: [
                    for (final size in [0, ...HttpOptions.chunkSizes])
                      (
                        value: size,
                        label: size == 0 ? 'Off' : formatChunkSize(size),
                        detail: null,
                        raw: null,
                      ),
                  ],
                  onPick: (size) {
                    setState(() => _chunkSize = size == 0 ? null : size);
                    _emit();
                  },
                ),
              ),
              Expanded(
                child: Text(
                  _chunkSize == null
                      ? 'One open-ended request: fastest on fast servers'
                      : 'Bounded range requests, for servers that slow '
                            'down one long request',
                  maxLines: 2,
                  style: hint,
                ),
              ),
            ],
          ),
        ),
        _boardSwitch('Reconnect', _reconnect, (v) {
          setState(() => _reconnect = v);
          _emit();
        }),
        _boardSwitch('Fail fast', _failFast, (v) {
          setState(() => _failFast = v);
          _emit();
        }, hint: 'Only with reconnection off in Settings, Connection'),
      ],
    );
  }

  Widget _headerRow(int i) {
    final row = _rows[i];
    final n = row.name.text.trim();
    // Each problem on its own field, which rings red, in a sentence.
    String? sentence(String? p) =>
        p == null ? null : '${p[0].toUpperCase()}${p.substring(1)}';
    final nameProblem = n.isEmpty ? null : sentence(headerNameProblem(n));
    final valueProblem = sentence(headerValueProblem(row.value.text));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top aligned: an error under one field must not move the other
        // field and the remove button down.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: AppTextField(
                controller: row.name,
                onChanged: (_) => setState(_emit),
                label: 'Header name',
                errorText: nameProblem,
                autocorrect: false,
                enableSuggestions: false,
                hint: 'Name',
                monospace: true,
              ),
            ),
            const SizedBox(width: Tokens.s8),
            Expanded(
              flex: 3,
              child: AppTextField(
                controller: row.value,
                onChanged: (_) => setState(_emit),
                label: 'Header value',
                errorText: valueProblem,
                autocorrect: false,
                enableSuggestions: false,
                hint: 'Value',
                monospace: true,
              ),
            ),
            const SizedBox(width: Tokens.s4),
            RowButton(
              icon: Icons.close_rounded,
              tooltip: 'Remove header',
              onPressed: () => _removeRow(i),
            ),
          ],
        ),
      ],
    );
  }
}
