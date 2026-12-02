import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/music/domain/music_rules.dart';
import 'package:connectly/features/music/domain/music_track.dart';

void main() {
  group('MusicRules', () {
    test('recognises supported local audio formats', () {
      expect(MusicRules.supportedFile('track.mp3'), isTrue);
      expect(MusicRules.supportedFile('recording.FLAC'), isTrue);
      expect(MusicRules.supportedFile('movie.mp4'), isFalse);
    });

    test('only accepts direct HTTPS audio URLs', () {
      expect(MusicRules.validStreamUrl('https://audio.example.com/song.mp3'), isTrue);
      expect(MusicRules.validStreamUrl('http://audio.example.com/song.mp3'), isFalse);
      expect(MusicRules.validStreamUrl('https://example.com/playlist'), isFalse);
    });

    test('cleans common file-name separators', () {
      expect(MusicRules.cleanTitle('my_favourite-song.mp3'), 'my favourite song');
    });

    test('does not expose private local file paths in Moment metadata', () {
      final track = MusicTrack(id: 'local:test', title: 'Private file', artist: 'Local audio', uri: '/private/device/song.mp3', source: 'local');
      expect(track.toMomentSoundtrack().containsKey('stream_url'), isFalse);
      expect(track.toMomentSoundtrack().containsValue('/private/device/song.mp3'), isFalse);
    });

    test('round-trips extracted audio tags and technical metadata', () {
      final track = MusicTrack(
        id: 'local:tagged',
        title: 'Tagged Song',
        artist: 'Example Artist',
        uri: '/private/device/song.flac',
        source: 'local',
        album: 'Example Album',
        albumArtist: 'Example Ensemble',
        genre: 'Jazz',
        year: 2024,
        trackNumber: 3,
        discNumber: 1,
        durationMs: 212000,
        artworkUrl: 'file:///private/app/artwork/cover.jpg',
        sampleRate: 96000,
        audioBitrate: 1800000,
        audioCodec: 'FLAC',
        audioChannels: 2,
        bitsPerSample: 24,
        comment: 'Studio master',
        lyrics: 'Sample lyric text',
        language: 'en',
        trackTotal: 12,
        discTotal: 2,
        performers: const <String>['Guest Vocalist'],
      );
      final restored = MusicTrack.fromJson(track.toJson());
      expect(restored.title, 'Tagged Song');
      expect(restored.albumArtist, 'Example Ensemble');
      expect(restored.genre, 'Jazz');
      expect(restored.year, 2024);
      expect(restored.trackNumber, 3);
      expect(restored.durationMs, 212000);
      expect(restored.artworkUrl, 'file:///private/app/artwork/cover.jpg');
      expect(restored.sampleRate, 96000);
      expect(restored.audioCodec, 'FLAC');
      expect(restored.bitsPerSample, 24);
      expect(restored.comment, 'Studio master');
      expect(restored.lyrics, 'Sample lyric text');
      expect(restored.language, 'en');
      expect(restored.trackTotal, 12);
      expect(restored.discTotal, 2);
      expect(restored.performers, <String>['Guest Vocalist']);
    });

    test('loads legacy saved tracks without newly added metadata fields', () {
      final restored = MusicTrack.fromJson(<String, dynamic>{
        'id': 'local:legacy',
        'title': 'Older import',
        'artist': 'Local audio',
        'uri': '/private/device/older.mp3',
        'source': 'local',
      });
      expect(restored.title, 'Older import');
      expect(restored.albumArtist, isNull);
      expect(restored.artworkUrl, isNull);
      expect(restored.durationMs, isNull);
    });

    test('shares only explicitly authorised HTTPS stream references with Moments', () {
      final track = MusicTrack(id: 'stream:test', title: 'Licensed stream', artist: 'Artist', uri: 'https://audio.example.com/song.mp3', source: 'external_url');
      expect(track.toMomentSoundtrack()['stream_url'], 'https://audio.example.com/song.mp3');
    });
  });
}
