import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_session/audio_session.dart';

import '../domain/music_track.dart';
import 'music_library_repository.dart';

class MusicAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  MusicAudioHandler() {
    final effects = <AndroidAudioEffect>[];
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) effects.add(equalizer);
    player = AudioPlayer(audioPipeline: AudioPipeline(androidAudioEffects: effects));
    _subscriptions.add(player.playbackEventStream.listen((_) => _broadcastState()));
    _subscriptions.add(player.currentIndexStream.listen(_onIndexChanged));
    _subscriptions.add(player.durationStream.listen((duration) {
      final track = currentTrack;
      if (track != null && duration != null) mediaItem.add(_mediaItem(track, duration: duration));
    }));
    _subscriptions.add(player.errorStream.listen((error) {
      playbackState.add(playbackState.value.copyWith(errorMessage: error.message, processingState: AudioProcessingState.error));
    }));
  }

  static MusicAudioHandler? instance;
  static Future<MusicAudioHandler>? _initialization;

  static Future<MusicAudioHandler> ensureInitialized() {
    if (instance != null) return Future.value(instance!);
    return _initialization ??= _initializeAndStore();
  }

  static Future<MusicAudioHandler> _initializeAndStore() async {
    try {
      final handler = await initialize();
      instance = handler;
      return handler;
    } catch (_) {
      _initialization = null;
      rethrow;
    }
  }

  late final AudioPlayer player;
  final AndroidEqualizer equalizer = AndroidEqualizer();
  final List<StreamSubscription<dynamic>> _subscriptions = <StreamSubscription<dynamic>>[];
  final MusicLibraryRepository library = MusicLibraryRepository();
  List<MusicTrack> _tracks = <MusicTrack>[];
  int? _lastRecordedIndex;
  bool _sessionListenersRegistered = false;
  MusicTrack? get currentTrack {
    final index = player.currentIndex;
    if (index == null || index < 0 || index >= _tracks.length) return null;
    return _tracks[index];
  }
  List<MusicTrack> get tracks => List<MusicTrack>.unmodifiable(_tracks);

  static Future<MusicAudioHandler> initialize() async {
    if (kIsWeb) {
      final music = MusicAudioHandler();
      await music._configureAudioSession();
      await music.restoreQueue();
      return music;
    }
    try {
      final handler = await AudioService.init(
        builder: MusicAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.connectly.music.playback',
          androidNotificationChannelName: 'Connectly Music',
          androidNotificationChannelDescription: 'Music playback controls',
          androidNotificationIcon: 'drawable/ic_music_notification',
          androidNotificationOngoing: true,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
          androidStopForegroundOnPause: true,
        ),
      );
      final music = handler as MusicAudioHandler;
      await music._configureAudioSession();
      await music.restoreQueue();
      return music;
    } catch (_) {
      // Keep local playback available if a platform media-session service
      // cannot initialise (for example, a Linux desktop without a D-Bus session).
      debugPrint('Connectly Music: native media session unavailable; using local playback controls.'); 
      final music = MusicAudioHandler();
      await music._configureAudioSession();
      await music.restoreQueue();
      return music;
    }
  }

  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      if (!_sessionListenersRegistered) {
        session.interruptionEventStream.listen((event) { if (event.begin) unawaited(pause()); });
        session.becomingNoisyEventStream.listen((_) { unawaited(pause()); });
        _sessionListenersRegistered = true;
      }
    } catch (_) { /* Some desktop audio backends do not expose audio-session controls. */ }
  }

  Future<void> restoreQueue() async {
    try {
      final saved = await library.savedQueue();
      final available = saved.where((track) => !track.isAppleCatalog && (!track.isLocal || File(track.uri).existsSync())).toList();
      if (available.isEmpty) return;
      _tracks = available;
      _lastRecordedIndex = 0;
      await player.setAudioSources(_tracks.map(_sourceFor).toList(), initialIndex: 0, initialPosition: Duration.zero, preload: false);
      queue.add(_tracks.map(_mediaItem).toList());
      mediaItem.add(_mediaItem(_tracks.first));
      _broadcastState();
    } catch (_) { /* A stale local file should not prevent the app from starting. */ }
  }

  Future<void> playTracks(List<MusicTrack> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    await _configureAudioSession();
    if (tracks.any((track) => track.isAppleCatalog)) {
      throw ArgumentError('Apple catalogue listings are store links, not playable audio sources.');
    }
    _tracks = List<MusicTrack>.from(tracks);
    _lastRecordedIndex = null;
    final safeIndex = initialIndex.clamp(0, _tracks.length - 1).toInt();
    final sources = _tracks.map(_sourceFor).toList();
    _lastRecordedIndex = safeIndex;
    queue.add(_tracks.map(_mediaItem).toList());
    await library.saveQueue(_tracks);
    await player.setAudioSources(sources, initialIndex: safeIndex, initialPosition: Duration.zero);
    mediaItem.add(_mediaItem(_tracks[safeIndex]));
    unawaited(library.recordPlayed(_tracks[safeIndex]));
    unawaited(player.play());
  }

  AudioSource _sourceFor(MusicTrack track) {
    final uri = track.isLocal ? Uri.file(track.uri) : Uri.parse(track.uri);
    return AudioSource.uri(uri, tag: _mediaItem(track));
  }

  MediaItem _mediaItem(MusicTrack track, {Duration? duration}) => MediaItem(
    id: track.id, title: track.title, artist: track.artist,
    album: track.album.isEmpty ? 'Connectly Music' : track.album,
    duration: duration ?? track.duration,
    artUri: track.artworkUrl == null ? null : Uri.tryParse(track.artworkUrl!),
    extras: <String, dynamic>{
      'source': track.source,
      'uri': track.uri,
      'storeUrl': track.storeUrl,
      if (track.albumArtist != null) 'albumArtist': track.albumArtist,
      if (track.genre != null) 'genre': track.genre,
      if (track.year != null) 'year': track.year,
      if (track.trackNumber != null) 'trackNumber': track.trackNumber,
      if (track.discNumber != null) 'discNumber': track.discNumber,
      if (track.sampleRate != null) 'sampleRate': track.sampleRate,
      if (track.audioBitrate != null) 'audioBitrate': track.audioBitrate,
      if (track.audioCodec != null) 'audioCodec': track.audioCodec,
      if (track.audioChannels != null) 'audioChannels': track.audioChannels,
      if (track.bitsPerSample != null) 'bitsPerSample': track.bitsPerSample,
      if (track.comment != null) 'comment': track.comment,
      if (track.language != null) 'language': track.language,
      if (track.trackTotal != null) 'trackTotal': track.trackTotal,
      if (track.discTotal != null) 'discTotal': track.discTotal,
      if (track.performers.isNotEmpty) 'performers': track.performers,
    },
  );

  void _onIndexChanged(int? index) {
    if (index == null || index < 0 || index >= _tracks.length) return;
    mediaItem.add(_mediaItem(_tracks[index]));
    if (_lastRecordedIndex != index) {
      _lastRecordedIndex = index;
      unawaited(library.recordPlayed(_tracks[index]));
    }
    _broadcastState();
  }

  void _broadcastState() {
    final state = player.playerState;
    final processing = switch (state.processingState) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };
    playbackState.add(PlaybackState(
      controls: <MediaControl>[
        MediaControl.skipToPrevious,
        state.playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const <MediaAction>{MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
      androidCompactActionIndices: const <int>[0, 1, 2],
      processingState: processing, playing: state.playing,
      updatePosition: player.position, bufferedPosition: player.bufferedPosition,
      speed: player.speed, queueIndex: player.currentIndex,
      repeatMode: switch (player.loopMode) { LoopMode.off => AudioServiceRepeatMode.none, LoopMode.one => AudioServiceRepeatMode.one, LoopMode.all => AudioServiceRepeatMode.all },
      shuffleMode: player.shuffleModeEnabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    ));
  }

  @override Future<void> play() async {
    await _configureAudioSession();
    if (player.processingState == ProcessingState.completed) await player.seek(Duration.zero);
    final track = currentTrack;
    if (track != null) unawaited(library.recordPlayed(track));
    await player.play();
  }
  @override Future<void> pause() => player.pause();
  @override Future<void> stop() async { await player.stop(); await super.stop(); }
  @override Future<void> seek(Duration position) => player.seek(position);
  @override Future<void> skipToNext() async { if (player.hasNext) await player.seekToNext(); }
  @override Future<void> skipToPrevious() async {
    if (player.position > const Duration(seconds: 3)) { await player.seek(Duration.zero); }
    else if (player.hasPrevious) { await player.seekToPrevious(); }
  }
  @override Future<void> skipToQueueItem(int index) async {
    if (index >= 0 && index < _tracks.length) await player.seek(Duration.zero, index: index);
  }
  @override Future<void> playMediaItem(MediaItem item) async {
    final index = _tracks.indexWhere((e) => e.id == item.id);
    if (index >= 0) await playTracks(_tracks, initialIndex: index);
  }

  Future<void> refreshTrackMetadata(List<MusicTrack> updatedTracks) async {
    if (updatedTracks.isEmpty || _tracks.isEmpty) return;
    final byId = <String, MusicTrack>{
      for (final track in updatedTracks) track.id: track,
    };
    var changed = false;
    _tracks = _tracks.map((track) {
      final replacement = byId[track.id];
      if (replacement == null) return track;
      changed = true;
      return replacement;
    }).toList(growable: true);
    if (!changed) return;
    queue.add(_tracks.map(_mediaItem).toList());
    final index = player.currentIndex;
    if (index != null && index >= 0 && index < _tracks.length) {
      mediaItem.add(_mediaItem(_tracks[index], duration: player.duration));
    }
    await library.saveQueue(_tracks);
    _broadcastState();
  }

  @override
  Future<void> removeQueueItem(MediaItem item) async {
    final index = _tracks.indexWhere((track) => track.id == item.id);
    await removeQueueItemAt(index);
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    await player.removeAudioSourceAt(index);
    _tracks.removeAt(index);
    queue.add(_tracks.map(_mediaItem).toList());
    _onIndexChanged(player.currentIndex);
    await library.saveQueue(_tracks);
    if (_tracks.isEmpty) { mediaItem.add(null); playbackState.add(PlaybackState(processingState: AudioProcessingState.idle)); }
  }
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _tracks.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (newIndex < 0 || newIndex >= _tracks.length) return;
    await player.moveAudioSource(oldIndex, newIndex);
    final item = _tracks.removeAt(oldIndex);
    _tracks.insert(newIndex, item);
    queue.add(_tracks.map(_mediaItem).toList());
    _onIndexChanged(player.currentIndex);
    await library.saveQueue(_tracks);
  }

  @override Future<void> setRepeatMode(AudioServiceRepeatMode mode) async {
    final loop = switch (mode) { AudioServiceRepeatMode.none => LoopMode.off, AudioServiceRepeatMode.one => LoopMode.one, AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => LoopMode.all };
    await player.setLoopMode(loop);
    _broadcastState();
  }
  @override Future<void> setShuffleMode(AudioServiceShuffleMode mode) async {
    await player.setShuffleModeEnabled(mode != AudioServiceShuffleMode.none);
    _broadcastState();
  }
  Future<void> toggleRepeat() async {
    final next = switch (player.loopMode) { LoopMode.off => AudioServiceRepeatMode.all, LoopMode.all => AudioServiceRepeatMode.one, LoopMode.one => AudioServiceRepeatMode.none };
    await setRepeatMode(next);
  }
  Future<void> toggleShuffle() async => setShuffleMode(player.shuffleModeEnabled ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all);
  Future<void> dispose() async { for (final sub in _subscriptions) { await sub.cancel(); } await player.dispose(); }
}
