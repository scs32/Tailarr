import 'package:flutter/material.dart';
import 'package:lunasea/modules.dart';
import 'package:lunasea/modules/chat/routes/conversations/route.dart';
import 'package:lunasea/modules/dashboard/routes/dashboard/route.dart';
import 'package:lunasea/router/routes.dart';
import 'package:lunasea/vendor.dart';

enum DashboardRoutes with LunaRoutesMixin {
  HOME('/dashboard'),
  CONVERSATIONS('conversations');

  @override
  final String path;

  const DashboardRoutes(this.path);

  @override
  LunaModule get module => LunaModule.DASHBOARD;

  @override
  bool isModuleEnabled(BuildContext context) => true;

  @override
  GoRoute get routes {
    switch (this) {
      case DashboardRoutes.HOME:
        return route(widget: const DashboardRoute());
      case DashboardRoutes.CONVERSATIONS:
        return route(widget: const ConversationsRoute());
    }
  }

  @override
  List<GoRoute> get subroutes => [
        if (this == DashboardRoutes.HOME) DashboardRoutes.CONVERSATIONS.routes,
      ];
}
