import 'package:material_ui/material_ui.dart';

import '../../../ui/layout/layout.dart';

/// The room beside the page's cards: 16, or 20 with a pointer, clear of
/// the scroll bar it brings.
double cardSide(BuildContext context) => context.layout.isPointer ? 20 : 16;
