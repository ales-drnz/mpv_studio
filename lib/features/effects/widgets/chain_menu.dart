import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../../../ui/tokens.dart';
import '../../../ui/widgets/focus_ring.dart';
import '../../../ui/widgets/round_icon_button.dart';
import '../../../ui/widgets/studio_popover.dart';
import '../../../ui/widgets/studio_snack.dart';
import '../rack_controller.dart';
import '../saved_chains.dart';
import 'rack_parts.dart';

/// The Chains button of the rack header and its panel: the saved chains
/// (a tap loads one, with an undo; the bin deletes one, with an undo),
/// "Save as" typed in place, and the chain copied to or pasted from the
/// clipboard. It is a popover, not a menu with dialogs behind it.
class ChainsButton extends StatefulWidget {
  const ChainsButton({
    super.key,
    required this.rack,
    required this.library,
    this.compact = false,
  });

  final RackController rack;
  final ChainLibrary library;
  final bool compact;

  @override
  State<ChainsButton> createState() => _ChainsButtonState();
}

class _ChainsButtonState extends State<ChainsButton> {
  final _popover = StudioPopoverController();

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StudioPopover(
    controller: _popover,
    maxWidth: 360,
    semanticLabel: 'Chains',
    builder: (_) => ChainPanel(
      rack: widget.rack,
      library: widget.library,
      // The toasts go to the page, which outlives the panel.
      messenger: context,
      onDone: _popover.close,
    ),
    child: RackHeaderButton(
      key: const ValueKey('rack-chains'),
      icon: Icons.bookmarks_outlined,
      label: 'Chains',
      tooltip: 'Save, load and share chains',
      compact: widget.compact,
      onTap: _popover.toggle,
    ),
  );
}

/// The content of the Chains popover.
class ChainPanel extends StatefulWidget {
  const ChainPanel({
    super.key,
    required this.rack,
    required this.library,
    required this.messenger,
    required this.onDone,
  });

  final RackController rack;
  final ChainLibrary library;

  /// Where the toasts show.
  final BuildContext messenger;

  /// Closes the panel, once a chain is loaded or copied.
  final VoidCallback onDone;

  @override
  State<ChainPanel> createState() => _ChainPanelState();
}

class _ChainPanelState extends State<ChainPanel> {
  final _name = TextEditingController();
  String? _nameError;
  String? _pasteError;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  RackController get _rack => widget.rack;
  ChainLibrary get _library => widget.library;

  void _toast(String message, {VoidCallback? undo}) {
    final at = widget.messenger;
    if (!at.mounted) return;
    showStudioSnack(
      at,
      message,
      actionLabel: undo == null ? null : 'Undo',
      onAction: undo,
    );
  }

  /// Plays [chain] and offers to go back to the one before.
  void _load(List<AudioEffect> chain, String message) {
    final before = _rack.chain.effects;
    _rack.replaceAll(chain);
    widget.onDone();
    _toast(message, undo: () => _rack.replaceAll(before));
  }

  void _save() {
    final key = _name.text.trim();
    if (key.isEmpty) {
      setState(() => _nameError = 'Give the chain a name.');
      return;
    }
    final replaced = _library.chains[key];
    _library.save(key, _rack.chain.effects);
    setState(() {
      _nameError = null;
      _name.clear();
    });
    if (replaced == null) {
      _toast('Saved "$key"');
    } else {
      _toast('Replaced "$key"', undo: () => _library.save(key, replaced));
    }
  }

  void _delete(String name) {
    final chain = _library.chains[name];
    if (chain == null) return;
    _library.delete(name);
    setState(() {});
    _toast('Deleted "$name"', undo: () => _library.save(name, chain));
  }

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(text: chainToText(_rack.chain.effects)),
    );
    widget.onDone();
    _toast('Chain copied as text');
  }

  Future<void> _paste() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      text = null;
    }
    final chain = chainFromText(text ?? '');
    if (!mounted) return;
    if (chain == null) {
      setState(() => _pasteError = 'The clipboard holds no effects chain.');
      return;
    }
    setState(() => _pasteError = null);
    _load(chain, 'Chain pasted');
  }

  @override
  Widget build(BuildContext context) {
    final saved = _library.chains;
    final hasChain = _rack.chain.effects.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('Saved chains', style: Tokens.labelLg),
        ),
        const SizedBox(height: Tokens.s8),
        if (saved.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Tokens.s8),
            child: Text(
              'None yet. Name this chain below to keep it.',
              style: Tokens.body.copyWith(color: Tokens.fgDim),
            ),
          )
        else
          for (final name in saved.keys)
            _SavedRow(
              name: name,
              onLoad: () => _load(saved[name]!, 'Loaded "$name"'),
              onDelete: () => _delete(name),
            ),
        const SizedBox(height: Tokens.s16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _name,
                enabled: hasChain,
                style: Tokens.body,
                cursorColor: Tokens.accent,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                onEditingComplete: () {},
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Name this chain',
                  errorText: _nameError,
                ),
              ),
            ),
            const SizedBox(width: Tokens.s8),
            FilledButton(
              onPressed: hasChain ? _save : null,
              child: const Text('Save'),
            ),
          ],
        ),
        const SizedBox(height: Tokens.s12),
        Wrap(
          spacing: Tokens.s8,
          runSpacing: Tokens.s8,
          children: [
            TextButton.icon(
              onPressed: hasChain ? _copy : null,
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy as text'),
            ),
            TextButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('Paste a chain'),
            ),
          ],
        ),
        if (_pasteError != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: Tokens.s4),
              child: Text(
                _pasteError!,
                style: Tokens.label.copyWith(color: Tokens.red),
              ),
            ),
          ),
      ],
    );
  }
}

class _SavedRow extends StatelessWidget {
  const _SavedRow({
    required this.name,
    required this.onLoad,
    required this.onDelete,
  });

  final String name;
  final VoidCallback onLoad;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(Tokens.rSm);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: 'Load "$name"',
            excludeSemantics: true,
            onTap: onLoad,
            child: FocusRing(
              shape: shape,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onLoad,
                  customBorder: shape,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: Tokens.s40),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Tokens.s8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.bookmark_rounded,
                            size: Tokens.iconMd,
                            color: Tokens.fgDim,
                          ),
                          const SizedBox(width: Tokens.s12),
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tokens.body,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        RoundIconButton(
          icon: Icons.delete_outline_rounded,
          size: Tokens.iconMd,
          tooltip: 'Delete "$name"',
          onTap: onDelete,
        ),
      ],
    );
  }
}
