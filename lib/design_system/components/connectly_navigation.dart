import 'package:flutter/material.dart';

import '../layout/connectly_scaffold.dart';

class ConnectlyTabBar extends StatelessWidget implements PreferredSizeWidget {
  const ConnectlyTabBar({super.key, required this.tabs, this.controller, this.isScrollable = false, this.onTap});
  final List<Widget> tabs;
  final TabController? controller;
  final bool isScrollable;
  final ValueChanged<int>? onTap;

  @override
  Size get preferredSize => const Size.fromHeight(48);

  @override
  Widget build(BuildContext context) => TabBar(controller: controller, tabs: tabs, isScrollable: isScrollable, onTap: onTap, tabAlignment: isScrollable ? TabAlignment.start : TabAlignment.fill);
}

class ConnectlyNavigationDrawer extends StatelessWidget {
  const ConnectlyNavigationDrawer({super.key, required this.selectedIndex, required this.onDestinationSelected, this.header});
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget? header;

  @override
  Widget build(BuildContext context) => NavigationDrawer(
    selectedIndex: selectedIndex,
    onDestinationSelected: onDestinationSelected,
    children: <Widget>[
      if (header != null) Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 12), child: header!),
      ...connectlyDestinations.map((item) => NavigationDrawerDestination(icon: Icon(item.icon), selectedIcon: Icon(item.selectedIcon), label: Text(item.label))),
    ],
  );
}

Future<T?> showConnectlyBottomSheet<T>({required BuildContext context, required WidgetBuilder builder, bool isScrollControlled = false}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: isScrollControlled,
  useSafeArea: true,
  showDragHandle: true,
  builder: builder,
);
