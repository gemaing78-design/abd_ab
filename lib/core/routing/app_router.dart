import 'package:flutter/material.dart';
import '../../features/figer/pages/figer_page.dart';

class AppRouter {
  AppRouter._();

  static const String root = '/';
  static const String dashboard = '/dashboard';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case dashboard:
        return _page(
          const FigerPage(),
          settings,
        );

      case root:
      default:
        return _page(
          const FigerPage(),
          settings,
        );
    }
  }

  static MaterialPageRoute<dynamic> _page(
    Widget child,
    RouteSettings settings,
  ) {
    return MaterialPageRoute<dynamic>(
      settings: settings,
      builder: (_) => child,
    );
  }
}