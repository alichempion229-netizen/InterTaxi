import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Shared route transitions for all full-screen pages.
abstract final class AppRoute {
  static const Duration _transitionDuration = Duration(milliseconds: 300);
  static const Duration _reverseTransitionDuration = Duration(milliseconds: 300);

  static Future<T?> push<T>(BuildContext context, Widget page) =>
      Navigator.of(context).push<T>(_route<T>(page));

  static Future<T?> pushModal<T>(BuildContext context, Widget page) =>
      Navigator.of(context).push<T>(_route<T>(page, modal: true));

  static Future<T?> replace<T, TO>(
    BuildContext context,
    Widget page, {
    TO? result,
  }) => Navigator.of(context).pushReplacement<T, TO>(
    _route<T>(page),
    result: result,
  );

  static Future<T?> replaceAll<T>(BuildContext context, Widget page) =>
      Navigator.of(context).pushAndRemoveUntil<T>(
        _route<T>(page),
        (_) => false,
      );

  static PageRouteBuilder<T> _route<T>(Widget page, {bool modal = false}) {
    return PageRouteBuilder<T>(
      opaque: true,
      fullscreenDialog: modal,
      transitionDuration: _transitionDuration,
      reverseTransitionDuration: _reverseTransitionDuration,
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
          return child;
        }
        return CupertinoPageTransition(
          primaryRouteAnimation: animation,
          secondaryRouteAnimation: secondaryAnimation,
          linearTransition: false,
          child: RepaintBoundary(child: child),
        );
      },
    );
  }
}
