import 'package:flutter/material.dart';

/// 路由观察者：连接页用它知道「盖在上面的路由（重连弹窗、设置页）退掉了」，
/// 补上自动进入观看模式。注册在 `MaterialApp.navigatorObservers`。
final RouteObserver<Route<void>> routeObserver = RouteObserver<Route<void>>();
