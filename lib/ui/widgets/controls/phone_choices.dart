import 'package:material_ui/material_ui.dart';

import '../../tokens.dart';
import 'board_dropdown.dart';

/// The choices of an open row, as radios 52 high; the current one on the
/// accent's wash.
class PhoneChoices<T> extends StatelessWidget {
  const PhoneChoices({
    super.key,
    required this.choices,
    required this.value,
    required this.onPick,
    this.enabled = true,
  });

  final List<BoardChoice<T>> choices;
  final T? value;
  final ValueChanged<T> onPick;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final c in choices)
        _PhoneOption(
          label: c.label,
          detail: c.detail,
          selected: c.value == value,
          onTap: enabled ? () => onPick(c.value) : null,
        ),
    ],
  );
}

class _PhoneOption extends StatelessWidget {
  const _PhoneOption({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = Tokens.shape(14);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Semantics(
        container: true,
        inMutuallyExclusiveGroup: true,
        checked: selected,
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: selected ? Tokens.accentWash : Colors.transparent,
          shape: shape,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                spacing: 14,
                children: [
                  _Radio(on: selected),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: Tokens.body.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: Tokens.fg,
                          ),
                        ),
                        if (detail != null)
                          Text(
                            detail!,
                            style: Tokens.body.copyWith(
                              fontSize: 12.5,
                              color: Tokens.fgDim,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Radio extends StatelessWidget {
  const _Radio({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    width: 20,
    height: 20,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      shape: CircleBorder(
        side: BorderSide(color: on ? Tokens.accent : Tokens.fgDim, width: 2),
      ),
    ),
    child: on
        ? Container(
            width: 10,
            height: 10,
            decoration: ShapeDecoration(
              color: Tokens.accent,
              shape: const CircleBorder(),
            ),
          )
        : null,
  );
}
