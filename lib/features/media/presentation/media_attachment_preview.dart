import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../domain/media_rules.dart';

class MediaAttachmentPreview extends StatefulWidget {
  const MediaAttachmentPreview({super.key,required this.url,required this.kind,required this.fileName,required this.fileSize});
  final String url,kind,fileName; final int fileSize;
  @override State<MediaAttachmentPreview> createState()=>_MediaAttachmentPreviewState();
}
class _MediaAttachmentPreviewState extends State<MediaAttachmentPreview>{ VideoPlayerController? controller; bool failed=false;
 @override void initState(){super.initState();if(widget.kind=='video'||widget.kind=='audio'){controller=VideoPlayerController.networkUrl(Uri.parse(widget.url))..initialize().then((_){if(mounted)setState((){});}).catchError((_){if(mounted)setState(()=>failed=true);});}}
 @override void dispose(){controller?.dispose();super.dispose();}
 @override Widget build(BuildContext context){
  if(widget.kind=='image')return Padding(padding:const EdgeInsets.only(top:8),child:ClipRRect(borderRadius:BorderRadius.circular(12),child:Image.network(widget.url,width:250,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.broken_image_outlined,size:48))));
  if(widget.kind=='video'||widget.kind=='audio'){
   final c=controller;
   if(failed)return _fileCard(context,Icons.error_outline,'Preview unavailable · Open file');
   if(c==null||!c.value.isInitialized)return const Padding(padding:EdgeInsets.all(10),child:SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2)));
   return Padding(padding:const EdgeInsets.only(top:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(widget.kind=='video')AspectRatio(aspectRatio:c.value.aspectRatio,child:ClipRRect(borderRadius:BorderRadius.circular(10),child:VideoPlayer(c))),Row(children:[IconButton(onPressed:()=>setState(()=>c.value.isPlaying?c.pause():c.play()),icon:Icon(c.value.isPlaying?Icons.pause_circle:Icons.play_circle,size:32)),Expanded(child:VideoProgressIndicator(c,allowScrubbing:true,padding:const EdgeInsets.symmetric(vertical:12))),if(widget.kind=='audio')const Icon(Icons.audiotrack,size:18)]),if(widget.kind=='audio')Text(widget.fileName,style:Theme.of(context).textTheme.labelSmall)]));
  }
  return _fileCard(context,Icons.description_outlined,'${widget.fileName} · ${MediaRules.formatBytes(widget.fileSize)}');
 }
 Widget _fileCard(BuildContext context,IconData icon,String label)=>Padding(padding:const EdgeInsets.only(top:8),child:OutlinedButton.icon(onPressed:()=>launchUrl(Uri.parse(widget.url),mode:LaunchMode.externalApplication),icon:Icon(icon),label:Text(label,maxLines:1,overflow:TextOverflow.ellipsis)));
}
