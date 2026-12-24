import 'package:flutter/widgets.dart';

import '../../../ui/tokens.dart';

/// A heading in the side panel's pages.
TextStyle get sideHeading => Tokens.body.copyWith(
  fontSize: 11.5,
  height: 16 / 11.5,
  fontWeight: FontWeight.w600,
  color: Tokens.fgFaint,
);

/// Commands, properties and values in the side panel.
TextStyle get sideMono => Tokens.numeric.copyWith(
  fontSize: 12.5,
  height: 18 / 12.5,
  fontWeight: FontWeight.w400,
  color: Tokens.fg,
);
