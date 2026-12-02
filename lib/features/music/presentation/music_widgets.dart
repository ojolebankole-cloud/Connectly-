import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../data/music_audio_handler.dart';
import 'music_artwork.dart';

class MusicMiniPlayer extends StatelessWidget {
  const MusicMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = MusicAudioHandler.instance;
    if (handler == null) return const SizedBox.shrink();
    return StreamBuilder(
      stream: handler.mediaItem,
      initialData: null,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item == null) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .6)),
          ),
          child: Row(children: [
            const SizedBox(width: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: musicArtwork(context, item.artUri?.toString(), size: 42),
            ),
            const SizedBox(width: 10),
            Expanded(child: InkWell(onTap: () => context.push('/music/now-playing'), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(item.artist ?? 'Unknown artist', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            ]))),
            IconButton(tooltip: 'Previous track', onPressed: handler.skipToPrevious, icon: const Icon(Icons.skip_previous_rounded)),
            StreamBuilder(stream: handler.playbackState, initialData: handler.playbackState.value, builder: (context, state) => IconButton(
              tooltip: state.data?.playing == true ? 'Pause' : 'Play',
              onPressed: state.data?.playing == true ? handler.pause : handler.play,
              icon: Icon(state.data?.playing == true ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 28),
            )),
            IconButton(tooltip: 'Next track', onPressed: handler.skipToNext, icon: const Icon(Icons.skip_next_rounded)),
            const SizedBox(width: 4),
          ]),
        );
      },
    );
  }
}
