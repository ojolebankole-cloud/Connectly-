import 'package:flutter/material.dart';

import '../tokens/app_tokens.dart';

abstract final class ConnectlyMotion {
  static Duration duration(BuildContext context, Duration requested) => MediaQuery.of(context).disableAnimations ? Duration.zero : requested;
  static Curve get standardCurve => Curves.easeOutCubic;
  static Curve get enterCurve => Curves.easeOutQuart;
  static Curve get exitCurve => Curves.easeInCubic;

  static Widget fade({required BuildContext context, required Widget child, required bool visible}) => AnimatedOpacity(
    opacity: visible ? 1 : 0,
    duration: duration(context, AppTokens.motionStandard),
    curve: standardCurve,
    child: child,
  );

  static Widget switcher({required BuildContext context, required Widget child}) => AnimatedSwitcher(
    duration: duration(context, AppTokens.motionStandard),
    switchInCurve: enterCurve,
    switchOutCurve: exitCurve,
    child: child,
  );

  static PageRouteBuilder<T> pageRoute<T>({required WidgetBuilder builder, RouteSettings? settings}) => PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => builder(context),
    transitionDuration: AppTokens.motionStandard,
    reverseTransitionDuration: AppTokens.motionFast,
    transitionsBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
      if (MediaQuery.of(context).disableAnimations) return child;
      final Animation<Offset> position = animation.drive(Tween<Offset>(begin: const Offset(.035, 0), end: Offset.zero).chain(CurveTween(curve: standardCurve)));
      return FadeTransition(opacity: animation, child: SlideTransition(position: position, child: child));
    },
  );
}
