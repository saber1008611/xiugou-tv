import 'package:flutter/material.dart';

/// Only the playback overlay uses a separate surface treatment.
class AppAppearance extends ThemeExtension<AppAppearance> {
  const AppAppearance({this.playerOverlay = false});
  final bool playerOverlay;
  bool get isClassic => false;

  static AppAppearance of(BuildContext context) =>
      Theme.of(context).extension<AppAppearance>() ?? const AppAppearance();

  @override
  AppAppearance copyWith({bool? playerOverlay}) =>
      AppAppearance(playerOverlay: playerOverlay ?? this.playerOverlay);

  @override
  AppAppearance lerp(covariant AppAppearance? other, double t) =>
      other == null || t < .5 ? this : other;
}

abstract final class ClassicTokens {
  static const double xsRadius = 4;
  static const double smallRadius = 8;
  static const double mediumRadius = 12;
  static const double largeRadius = 16;
  static const double body = 12;
  static const double label = 13;
  static const double title = 14;
  static const double section = 16;
  static const double heading = 18;
  static const double pageTitle = 20;
  static const double display = 38;
  static const Duration motionExit = Duration(milliseconds: 140);
  static const Duration rowScroll = Duration(milliseconds: 350);
  static const Curve ease = Curves.easeOutCubic;
}
