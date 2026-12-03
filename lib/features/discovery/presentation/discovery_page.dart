import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../design_system/components/connectly_avatar.dart';
import '../../../design_system/components/connectly_card.dart';
import '../../../design_system/layout/connectly_scaffold.dart';
import '../data/discovery_repository.dart';
import '../domain/discovery_providers.dart';
import '../domain/discovery_rules.dart';

class DiscoveryPage extends ConsumerStatefulWidget {
  const DiscoveryPage({super.key, this.initialCategory = 'all'});

  final String initialCategory;

  @override
  ConsumerState<DiscoveryPage> createState() => _DiscoveryPageState();
}

class _DiscoveryPageState extends ConsumerState<DiscoveryPage> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String _category = 'all';
  Map<String, dynamic> _results = <String, dynamic>{};
  Map<String, dynamic> _home = <String, dynamic>{};
  List<Map<String, dynamic>> _history = <Map<String, dynamic>>[];
  bool _loading = false;
  bool _homeLoading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _offlineCache = false;
  bool _homeOffline = false;
  String? _error;
  int _offset = 0;
  int _requestVersion = 0;

  static const Map<String, String> _labels = <String, String>{
    'all': 'All',
    'users': 'People',
    'posts': 'Posts',
    'moments': 'Moments',
    'hashtags': 'Hashtags',
    'communities': 'Communities',
  };

  @override
  void initState() {
    super.initState();
    _category = DiscoveryRules.categories.contains(widget.initialCategory)
        ? widget.initialCategory
        : 'all';
    unawaited(_loadHome());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  DiscoveryRepository get _repository => ref.read(discoveryRepositoryProvider);

  Future<void> _loadHome() async {
    if (!mounted) return;
    setState(() => _homeLoading = true);
    Object? homeError;
    Map<String, dynamic> home = _home;
    List<Map<String, dynamic>> history = <Map<String, dynamic>>[];
    try {
      home = await _repository.discoveryHome();
    } catch (error) {
      homeError = error;
    }
    try {
      history = await _repository.searchHistory();
    } catch (_) {
      // Search history is optional and should not prevent offline discovery.
    }
    if (!mounted) return;
    setState(() {
      _home = home;
      _history = history;
      _homeOffline = home['_offline_cache'] == true;
      _homeLoading = false;
      _error = homeError != null && _home.isEmpty ? _message(homeError) : null;
    });
  }

  void _onQueryChanged(String value) {
    ++_requestVersion;
    _debounce?.cancel();
    final String query = DiscoveryRules.normalizeQuery(value);
    setState(() {
      _query = query;
      _error = null;
      _offlineCache = false;
      _loading = false;
      _loadingMore = false;
      _offset = 0;
      _results = <String, dynamic>{};
      _hasMore = false;
      _loading = false;
      _loadingMore = false;
    });
    if (DiscoveryRules.validateQuery(query) != null) return;
    _debounce = Timer(const Duration(milliseconds: 420), () {
      unawaited(_runSearch());
    });
  }

  Future<void> _runSearch({bool append = false}) async {
    final String query = _query;
    if (DiscoveryRules.validateQuery(query) != null) return;
    final int version = ++_requestVersion;
    final int requestedOffset = append ? _offset : 0;
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _offlineCache = false;
      }
    });
    try {
      final Map<String, dynamic> response = await _repository.search(
        query,
        category: _category,
        limit: 20,
        offset: requestedOffset,
      );
      if (!mounted || version != _requestVersion) return;
      final bool cached = response['_offline_cache'] == true;
      final String resultKey = switch (_category) {
        'users' => 'users',
        'posts' => 'posts',
        'moments' => 'moments',
        'hashtags' => 'hashtags',
        'communities' => 'communities',
        _ => 'users',
      };
      final int fetchedCount = (response[resultKey] as List<dynamic>? ?? <dynamic>[]).length;
      setState(() {
        if (append) {
          for (final String key in const <String>['users', 'posts', 'moments', 'hashtags', 'communities']) {
            final List<dynamic> previous = List<dynamic>.from(_results[key] as List<dynamic>? ?? <dynamic>[]);
            previous.addAll(response[key] as List<dynamic>? ?? <dynamic>[]);
            _results[key] = previous;
          }
        } else {
          _results = response;
        }
        _offlineCache = cached;
        _loading = false;
        _loadingMore = false;
        _offset = requestedOffset + 20;
        _hasMore = _category != 'all' && fetchedCount >= 20;
      });
      if (!cached) {
        unawaited(_refreshHistory());
      }
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = _message(error);
      });
    }
  }

  List<dynamic> get _selectedResults {
    final String key = switch (_category) {
      'users' => 'users',
      'posts' => 'posts',
      'moments' => 'moments',
      'hashtags' => 'hashtags',
      'communities' => 'communities',
      _ => 'users',
    };
    return List<dynamic>.from(_results[key] as List<dynamic>? ?? <dynamic>[]);
  }

  Future<void> _refreshHistory() async {
    try {
      final List<Map<String, dynamic>> history = await _repository.searchHistory();
      if (mounted) setState(() => _history = history);
    } catch (_) {
      // History is supplementary; a history request must not interrupt search.
    }
  }

  void _selectCategory(String category) {
    if (_category == category) return;
    setState(() {
      _category = category;
      _offset = 0;
      _results = <String, dynamic>{};
      _hasMore = false;
    });
    if (_query.length >= 2) unawaited(_runSearch());
  }

  void _searchFromHistory(String query) {
    _debounce?.cancel();
    _searchController.text = query;
    _searchController.selection = TextSelection.collapsed(offset: query.length);
    _onQueryChanged(query);
    _debounce?.cancel();
    unawaited(_runSearch());
  }

  void _searchHashtag(String tag) {
    final String query = '#$tag';
    _debounce?.cancel();
    _searchController.text = query;
    _searchController.selection = TextSelection.collapsed(offset: query.length);
    _selectCategory('all');
    _onQueryChanged(query);
    _debounce?.cancel();
    unawaited(_runSearch());
  }

  Future<void> _clearHistory() async {
    try {
      await _repository.clearSearchHistory();
      if (mounted) setState(() => _history.clear());
    } catch (error) {
      _showMessage(_message(error));
    }
  }

  Future<void> _follow(Map<String, dynamic> person) async {
    try {
      await _repository.followCreator(
        person['id'] as String,
        isPrivate: person['is_private'] == true,
      );
      if (!mounted) return;
      _showMessage(person['is_private'] == true ? 'Follow request sent.' : 'You are now following this person.');
      await _loadHome();
      if (_query.length >= 2) await _runSearch();
    } catch (error) {
      _showMessage(_message(error));
    }
  }

  Future<void> _dismissCreator(String id) async {
    try {
      await _repository.dismissCreator(id);
      if (!mounted) return;
      await _loadHome();
    } catch (error) {
      _showMessage(_message(error));
    }
  }

  Future<void> _showPrivacySettings() async {
    Map<String, dynamic> settings;
    try {
      settings = await _repository.settings();
    } catch (error) {
      _showMessage(_message(error));
      return;
    }
    bool searchable = settings['profile_searchable'] != false;
    bool recommendations = settings['recommendations_enabled'] != false;
    bool history = settings['search_history_enabled'] != false;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) => AlertDialog(
          title: const Text('Search privacy'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show my profile in search'),
                subtitle: const Text('People can find your profile by name or username. Private content remains protected.'),
                value: searchable,
                onChanged: (bool value) => setDialogState(() => searchable = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Recommend my profile'),
                subtitle: const Text('Allow Connectly to suggest your public profile to others.'),
                value: recommendations,
                onChanged: (bool value) => setDialogState(() => recommendations = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Save search history'),
                subtitle: const Text('Keep your recent searches in your account. Turning this off clears them.'),
                value: history,
                onChanged: (bool value) => setDialogState(() => history = value),
              ),
              const SizedBox(height: 8),
              Text(
                'Private messages, Journal documents and private community conversations are never included in global search.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  await _repository.saveSettings(
                    profileSearchable: searchable,
                    recommendationsEnabled: recommendations,
                    searchHistoryEnabled: history,
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  await _loadHome();
                  _showMessage('Search privacy settings saved.');
                } catch (error) {
                  _showMessage(_message(error));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  String _message(Object error) => error is PostgrestException ? error.message : error.toString();

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _titleCase(String value) => _labels[value] ?? value;

  @override
  Widget build(BuildContext context) {
    final bool searching = _query.length >= 2;
    final bool wide = MediaQuery.sizeOf(context).width >= 760;
    return ConnectlyScaffold(
      title: 'Discover',
      selectedIndex: 0,
      onDestinationSelected: (int index) {
        if (index == 0) context.go('/home');
        if (index == 1) context.go('/moments');
        if (index == 2) context.go('/messages');
        if (index == 3) context.go('/communities');
        if (index == 4) context.go('/profile');
      },
      actions: <Widget>[
        IconButton(
          tooltip: 'Search privacy settings',
          onPressed: _showPrivacySettings,
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: ListView(
            padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 18, wide ? 28 : 14, 40),
            children: <Widget>[
              Text('Find your people and interests', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              Text('Search people, posts, Moments, hashtags and public communities.', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              ConnectlyCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Row(
                  children: <Widget>[
                    const Icon(Icons.search_rounded),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        maxLength: 100,
                        maxLengthEnforcement: MaxLengthEnforcement.enforced,
                        onChanged: _onQueryChanged,
                        onSubmitted: (String value) {
                          _debounce?.cancel();
                          _onQueryChanged(value);
                          _debounce?.cancel();
                          if (value.trim().length >= 2) unawaited(_runSearch());
                        },
                        decoration: const InputDecoration(
                          hintText: 'Search Connectly',
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                    if (_searchController.text.isNotEmpty)
                      IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          _onQueryChanged('');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _labels.entries.map((MapEntry<String, String> entry) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.value),
                      selected: _category == entry.key,
                      onSelected: (_) => _selectCategory(entry.key),
                    ),
                  )).toList(),
                ),
              ),
              if (searching) ..._buildSearchResults() else ..._buildDiscoveryHome(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDiscoveryHome() {
    final List<dynamic> trending = List<dynamic>.from(_home['trending'] as List<dynamic>? ?? <dynamic>[]);
    final List<dynamic> creators = List<dynamic>.from(_home['creators'] as List<dynamic>? ?? <dynamic>[]);
    return <Widget>[
      if (_homeOffline) const Padding(
        padding: EdgeInsets.only(top: 16),
        child: _InfoBanner(text: 'You are offline. Showing cached public discovery suggestions for this account.'),
      ),
      if (_history.isNotEmpty) ...<Widget>[
        const SizedBox(height: 22),
        _SectionHeading(
          title: 'Recent searches',
          trailing: TextButton(onPressed: _clearHistory, child: const Text('Clear')),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _history.map((Map<String, dynamic> item) {
            final String query = item['query_text'] as String? ?? '';
            return ActionChip(
              avatar: const Icon(Icons.history_rounded, size: 17),
              label: Text(query),
              onPressed: () => _searchFromHistory(query),
            );
          }).toList(),
        ),
      ],
      const SizedBox(height: 22),
      _SectionHeading(title: 'Trending topics', trailing: const Icon(Icons.trending_up_rounded)),
      if (_homeLoading && trending.isEmpty)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
      else if (trending.isEmpty)
        const _EmptyHint(text: 'Trending topics will appear when conversations reach a genuine activity threshold.')
      else
        ...trending.map((dynamic raw) {
          final Map<String, dynamic> tag = Map<String, dynamic>.from(raw as Map<Object?, Object?>);
          return Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: ConnectlyCard(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
              onTap: _homeOffline ? null : () => _searchHashtag(tag['tag'] as String? ?? ''),
              child: Row(
                children: <Widget>[
                  CircleAvatar(radius: 20, child: const Icon(Icons.tag_rounded)),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                    Text('#${tag['tag']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${tag['content_count']} posts and Moments · ${tag['creator_count']} creators', style: Theme.of(context).textTheme.bodySmall),
                  ])),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          );
        }),
      const SizedBox(height: 18),
      _SectionHeading(title: 'Creators to discover', trailing: const Icon(Icons.auto_awesome_outlined)),
      if (_homeLoading && creators.isEmpty)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
      else if (creators.isEmpty)
        _EmptyHint(text: _homeOffline
            ? 'Creator suggestions need an internet connection. Cached public trends remain available.'
            : 'Creator suggestions will grow as more people follow and connect on Connectly.')
      else
        ...creators.map((dynamic raw) => _creatorCard(Map<String, dynamic>.from(raw as Map<Object?, Object?>), recommended: true)),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
    ];
  }

  List<Widget> _buildSearchResults() {
    final List<Widget> widgets = <Widget>[];
    if (_offlineCache) {
      widgets.add(const Padding(
        padding: EdgeInsets.only(top: 12),
        child: _InfoBanner(text: 'You are offline. Showing your most recently cached results for this account.'),
      ));
    }
    if (_loading && _results.isEmpty) {
      widgets.add(const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator())));
      return widgets;
    }
    if (_error != null && _results.isEmpty) {
      widgets.add(Padding(
        padding: const EdgeInsets.only(top: 18),
        child: ConnectlyCard(child: Column(children: <Widget>[
          const Icon(Icons.wifi_off_rounded, size: 36),
          const SizedBox(height: 8),
          Text(_error!, textAlign: TextAlign.center),
          TextButton(onPressed: () => _runSearch(), child: const Text('Try again')),
        ])),
      ));
      return widgets;
    }

    if (_category == 'all') {
      final Map<String, String> keys = <String, String>{
        'users': 'People',
        'posts': 'Posts',
        'moments': 'Moments',
        'hashtags': 'Hashtags',
        'communities': 'Public communities',
      };
      bool any = false;
      for (final MapEntry<String, String> entry in keys.entries) {
        final List<dynamic> items = List<dynamic>.from(_results[entry.key] as List<dynamic>? ?? <dynamic>[]);
        if (items.isEmpty) continue;
        any = true;
        widgets.add(const SizedBox(height: 20));
        widgets.add(_SectionHeading(
          title: entry.value,
          trailing: TextButton(
            onPressed: () => _selectCategory(entry.key),
            child: const Text('See all'),
          ),
        ));
        widgets.addAll(_renderItems(entry.key, items));
      }
      if (!any && !_loading) {
        widgets.add(const Padding(padding: EdgeInsets.only(top: 32), child: _EmptyHint(text: 'No matching people, posts, Moments, hashtags or public communities were found. Try a shorter or different search.')));
      }
    } else {
      final List<dynamic> items = _selectedResults;
      widgets.add(const SizedBox(height: 18));
      widgets.add(_SectionHeading(title: _titleCase(_category)));
      if (items.isEmpty && !_loading) {
        widgets.add(const _EmptyHint(text: 'No results found in this category. Try another spelling or search category.'));
      } else {
        widgets.addAll(_renderItems(_category, items));
      }
      if (_hasMore) {
        widgets.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: FilledButton.tonal(
              onPressed: _loadingMore ? null : () => _runSearch(append: true),
              child: _loadingMore ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Load more'),
            ),
          ),
        ));
      }
    }
    if (_loadingMore) widgets.add(const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator())));
    if (_error != null) widgets.add(Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))));
    return widgets;
  }

  List<Widget> _renderItems(String category, List<dynamic> items) {
    return items.map((dynamic raw) {
      final Map<String, dynamic> item = Map<String, dynamic>.from(raw as Map<Object?, Object?>);
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: switch (category) {
          'users' => _personCard(item),
          'posts' => _postCard(item),
          'moments' => _momentCard(item),
          'hashtags' => _hashtagCard(item),
          'communities' => _communityCard(item),
          _ => const SizedBox.shrink(),
        },
      );
    }).toList();
  }

  Widget _personCard(Map<String, dynamic> person) {
    final String name = person['display_name'] as String? ?? 'Connectly member';
    final String? avatarPath = person['avatar_path'] as String?;
    final String? avatar = avatarPath == null ? null : Supabase.instance.client.storage.from('profile-media').getPublicUrl(avatarPath);
    return ConnectlyCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => context.push('/profile/${person['id']}'),
      child: Row(children: <Widget>[
        ConnectlyAvatar(initials: name, image: avatar == null ? null : NetworkImage(avatar), size: 46),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Row(children: <Widget>[
            Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
            if (person['is_verified'] == true) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.verified_rounded, color: Colors.blue, size: 16)),
          ]),
          Text('@${person['username'] ?? 'connectly'}', style: Theme.of(context).textTheme.bodySmall),
          if (person['is_private'] == true) Text('Private account', style: Theme.of(context).textTheme.labelSmall),
        ])),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right_rounded),
      ]),
    );
  }

  Widget _creatorCard(Map<String, dynamic> person, {required bool recommended}) {
    final String name = person['display_name'] as String? ?? 'Connectly creator';
    final String? path = person['avatar_path'] as String?;
    final String? avatar = path == null ? null : Supabase.instance.client.storage.from('profile-media').getPublicUrl(path);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: ConnectlyCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: <Widget>[
          ConnectlyAvatar(initials: name, image: avatar == null ? null : NetworkImage(avatar), size: 46),
          const SizedBox(width: 12),
          Expanded(child: InkWell(
            onTap: () => context.push('/profile/${person['id']}'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Row(children: <Widget>[
                Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                if (person['is_verified'] == true) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.verified_rounded, color: Colors.blue, size: 16)),
              ]),
              Text('@${person['username'] ?? 'connectly'}', style: Theme.of(context).textTheme.bodySmall),
              Text('${person['mutual_count'] ?? 0} mutual connections', style: Theme.of(context).textTheme.labelSmall),
            ]),
          )),
          IconButton(
            tooltip: 'Hide suggestion',
            onPressed: recommended ? () => _dismissCreator(person['id'] as String) : null,
            icon: const Icon(Icons.close_rounded, size: 19),
          ),
          FilledButton.tonal(onPressed: () => _follow(person), child: const Text('Follow')),
        ]),
      ),
    );
  }

  Widget _postCard(Map<String, dynamic> post) {
    final Map<String, dynamic> author = Map<String, dynamic>.from(post['profiles'] as Map<Object?, Object?>? ?? <String, dynamic>{});
    final String name = author['display_name'] as String? ?? 'Connectly member';
    return ConnectlyCard(
      padding: const EdgeInsets.all(15),
      onTap: _offlineCache ? null : () => context.push('/search/post/${post['id']}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          const Icon(Icons.article_outlined, size: 19),
          const SizedBox(width: 8),
          Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700))),
          Text(_dateLabel(post['created_at'] as String?), style: Theme.of(context).textTheme.labelSmall),
        ]),
        if ((post['body'] as String? ?? '').isNotEmpty) Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(post['body'] as String, maxLines: 4, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(height: 7),
        Text(_offlineCache ? 'Connect to open this post' : 'Open post', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      ]),
    );
  }

  Widget _momentCard(Map<String, dynamic> moment) {
    final Map<String, dynamic> creator = Map<String, dynamic>.from(moment['profiles'] as Map<Object?, Object?>? ?? <String, dynamic>{});
    final String name = creator['display_name'] as String? ?? 'Connectly creator';
    return ConnectlyCard(
      padding: const EdgeInsets.all(15),
      onTap: _offlineCache ? null : () => context.push('/moment-view', extra: moment),
      child: Row(children: <Widget>[
        CircleAvatar(radius: 22, child: Icon(moment['media_type'] == 'video' ? Icons.play_arrow_rounded : Icons.image_outlined)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(moment['caption'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
          Text('${moment['like_count'] ?? 0} likes · ${moment['comment_count'] ?? 0} comments', style: Theme.of(context).textTheme.labelSmall),
        ])),
        const Icon(Icons.chevron_right_rounded),
      ]),
    );
  }

  Widget _hashtagCard(Map<String, dynamic> hashtag) {
    final String tag = hashtag['tag'] as String? ?? '';
    return ConnectlyCard(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      onTap: _offlineCache ? null : () => _searchHashtag(tag),
      child: Row(children: <Widget>[
        CircleAvatar(radius: 20, child: const Icon(Icons.tag_rounded)),
        const SizedBox(width: 12),
        Expanded(child: Text('#$tag', style: const TextStyle(fontWeight: FontWeight.w700))),
        Text('${hashtag['content_count'] ?? 0} items', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 8),
        const Icon(Icons.chevron_right_rounded),
      ]),
    );
  }

  Widget _communityCard(Map<String, dynamic> community) {
    return ConnectlyCard(
      padding: const EdgeInsets.all(15),
      onTap: _offlineCache ? null : () => context.push('/community/${community['id']}'),
      child: Row(children: <Widget>[
        const CircleAvatar(radius: 22, child: Icon(Icons.groups_rounded)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Text(community['name'] as String? ?? 'Community', style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(community['description'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
          Text('${community['member_count'] ?? 0} members · Public', style: Theme.of(context).textTheme.labelSmall),
        ])),
        const Icon(Icons.chevron_right_rounded),
      ]),
    );
  }

  String _dateLabel(String? value) {
    final DateTime? date = DateTime.tryParse(value ?? '')?.toLocal();
    if (date == null) return '';
    final Duration age = DateTime.now().difference(date);
    if (age.inDays > 0) return '${age.inDays}d ago';
    if (age.inHours > 0) return '${age.inHours}h ago';
    if (age.inMinutes > 0) return '${age.inMinutes}m ago';
    return 'Just now';
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(children: <Widget>[
      Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
      if (trailing != null) trailing!,
    ]),
  );
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => ConnectlyCard(
    variant: ConnectlyCardVariant.subtle,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: <Widget>[
        Icon(Icons.explore_outlined, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ]),
    ),
  );
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(children: <Widget>[
      const Icon(Icons.cloud_off_rounded),
      const SizedBox(width: 10),
      Expanded(child: Text(text)),
    ]),
  );
}
