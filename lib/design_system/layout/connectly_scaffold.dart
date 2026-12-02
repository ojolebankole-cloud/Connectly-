import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';

import '../../features/music/presentation/music_widgets.dart';
import '../tokens/app_tokens.dart';

class ConnectlyDestination {
  const ConnectlyDestination({required this.label, required this.icon, required this.selectedIcon});
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const List<ConnectlyDestination> connectlyDestinations = <ConnectlyDestination>[
  ConnectlyDestination(label: 'Home', icon: Icons.home_outlined, selectedIcon: Icons.home_rounded),
  ConnectlyDestination(label: 'Moments', icon: Icons.play_circle_outline_rounded, selectedIcon: Icons.play_circle_rounded),
  ConnectlyDestination(label: 'Messages', icon: Icons.chat_bubble_outline_rounded, selectedIcon: Icons.chat_bubble_rounded),
  ConnectlyDestination(label: 'Communities', icon: Icons.groups_outlined, selectedIcon: Icons.groups_rounded),
  ConnectlyDestination(label: 'Profile', icon: Icons.person_outline_rounded, selectedIcon: Icons.person_rounded),
];

class ConnectlyScaffold extends StatelessWidget {
  const ConnectlyScaffold({super.key, required this.body, required this.selectedIndex, required this.onDestinationSelected, this.title = 'Connectly', this.actions = const <Widget>[], this.floatingActionButton});
  final Widget body;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final String title;
  final List<Widget> actions;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final bool desktop = width >= AppTokens.expandedBreakpoint;
    final bool compact = width < AppTokens.compactBreakpoint;
    if (desktop) {
      return Scaffold(
        body: SafeArea(child: Row(children: <Widget>[
          NavigationRail(
            selectedIndex: selectedIndex,
            onDestinationSelected: onDestinationSelected,
            labelType: NavigationRailLabelType.all,
            leading: const Padding(padding: EdgeInsets.only(top: 20, bottom: 28), child: _BrandCompact()),
            destinations: connectlyDestinations.map((item) => NavigationRailDestination(icon: Icon(item.icon), selectedIcon: Icon(item.selectedIcon), label: Text(item.label))).toList(),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: Column(children: <Widget>[
            _DesktopTopBar(title: title, actions: <Widget>[IconButton(tooltip: 'Connectly Camera', onPressed: () => context.push('/camera'), icon: const Icon(Icons.camera_alt_outlined)), IconButton(tooltip: 'Connectly Music', onPressed: () => context.push('/music'), icon: const Icon(Icons.headphones_rounded)), IconButton(tooltip: 'Connectly Video Studio', onPressed: () => context.push('/video-studio'), icon: const Icon(Icons.movie_creation_outlined)), if (title != 'Journal & Documents') IconButton(tooltip: 'Journal & Documents', onPressed: () => context.push('/journal'), icon: const Icon(Icons.menu_book_outlined)), ...actions]),
            Expanded(child: body),
            const MusicMiniPlayer(),
          ])),
        ])),
        floatingActionButton: floatingActionButton,
      );
    }
    return Scaffold(
      appBar: AppBar(title: compact ? Row(mainAxisSize: MainAxisSize.min, children: <Widget>[Icon(Icons.chat_bubble_rounded, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 9), const Text('Connectly')]) : Text(title), actions: <Widget>[IconButton(tooltip: 'Connectly Camera', onPressed: () => context.push('/camera'), icon: const Icon(Icons.camera_alt_outlined)), IconButton(tooltip: 'Connectly Music', onPressed: () => context.push('/music'), icon: const Icon(Icons.headphones_rounded)), IconButton(tooltip: 'Connectly Video Studio', onPressed: () => context.push('/video-studio'), icon: const Icon(Icons.movie_creation_outlined)), if (title != 'Journal & Documents') IconButton(tooltip: 'Journal & Documents', onPressed: () => context.push('/journal'), icon: const Icon(Icons.menu_book_outlined)), ...actions]),
      body: SafeArea(child: body),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[const MusicMiniPlayer(), NavigationBar(height: 72, selectedIndex: selectedIndex, onDestinationSelected: onDestinationSelected, destinations: connectlyDestinations.map((item) => NavigationDestination(icon: Icon(item.icon), selectedIcon: Icon(item.selectedIcon), label: item.label)).toList())]),
      floatingActionButton: floatingActionButton,
    );
  }
}

class _BrandCompact extends StatelessWidget {
  const _BrandCompact();
  @override
  Widget build(BuildContext context) => Icon(Icons.chat_bubble_rounded, color: Theme.of(context).colorScheme.primary, size: 30);
}

class _DesktopTopBar extends StatelessWidget {
  const _DesktopTopBar({required this.title, required this.actions});
  final String title;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(28, 16, 28, 12), child: Row(children: <Widget>[Text(title, style: Theme.of(context).textTheme.titleLarge), const Spacer(), ...actions]));
}
