import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../domain/moment_rules.dart';

class MomentRepository {
  MomentRepository(this.client);
  final SupabaseClient client;
  static const bucket = 'moments-media';
  String? get uid => client.auth.currentUser?.id;

  Future<List<Map<String,dynamic>>> getFeed({required String mode, String? before, int limit=12, String? creatorId, String? hashtag}) async {
    var q = client.from('moments').select('id,creator_id,caption,media_type,storage_path,mime_type,visibility,created_at,like_count,comment_count,share_count,view_count,profiles!moments_creator_id_fkey(id,username,display_name,avatar_path,is_verified),moment_hashtags(tag),soundtrack');
    if (creatorId != null) q = q.eq('creator_id', creatorId);
    if (mode == 'following') {
      final follows = await client.from('user_follows').select('followed_id').eq('follower_id', uid!).eq('status','accepted');
      final ids = (follows as List).map((e)=>e['followed_id'] as String).toList();
      if (ids.isEmpty) return [];
      q = q.inFilter('creator_id', ids);
    }
    if (hashtag != null) {
      final rows = await client.from('moment_hashtags').select('moment_id').eq('tag',hashtag.toLowerCase());
      final ids = (rows as List).map((e)=>e['moment_id'] as String).toList();
      if (ids.isEmpty) return [];
      q = q.inFilter('id',ids);
    }
    if (before != null) q = q.lt('created_at',before);
    final orderedQuery = q.order('created_at',ascending:false);
    final rows = await orderedQuery.limit(limit);
    final result = rows.cast<Map<String,dynamic>>();
    if (result.isEmpty) return result;
    final ids = result.map((e)=>e['id'] as String).toList();
    final liked = await client.from('moment_likes').select('moment_id').eq('user_id',uid!).inFilter('moment_id',ids);
    final saved = await client.from('moment_bookmarks').select('moment_id').eq('user_id',uid!).inFilter('moment_id',ids);
    final likes = (liked as List).map((e)=>e['moment_id'] as String).toSet();
    final bookmarks = (saved as List).map((e)=>e['moment_id'] as String).toSet();
    for(final row in result){ row['is_liked']=likes.contains(row['id']); row['is_saved']=bookmarks.contains(row['id']); }
    if(mode=='for_you'||mode=='trending'){ final now=DateTime.now(); result.sort((a,b){ double score(Map<String,dynamic> x){ final age=now.difference(DateTime.parse(x['created_at'] as String).toLocal()).inHours; final engagement=((x['like_count'] as num?)?.toDouble()??0)*3+((x['comment_count'] as num?)?.toDouble()??0)*4+((x['share_count'] as num?)?.toDouble()??0)*5+((x['view_count'] as num?)?.toDouble()??0)*0.05; return mode=='trending'?engagement/(1+age/72):engagement/(1+age/24); } return score(b).compareTo(score(a)); }); }
    return result;
  }

  Future<void> create({required PlatformFile file, required String caption, required String visibility, Map<String, dynamic>? soundtrack}) async {
    final id=uid; if(id==null) throw AuthException('Sign in to publish a Moment.');
    final Uint8List? bytes=file.bytes; if(bytes==null||bytes.isEmpty) throw ArgumentError('Could not read the selected file.');
    final ext=file.extension?.toLowerCase()??''; final error=MomentRules.validate(extension:ext,size:bytes.length); if(error!=null) throw ArgumentError(error);
    if(caption.length>2200) throw ArgumentError('Captions can contain up to 2,200 characters.');
    final bool video=MomentRules.videoTypes.contains(ext);
    final mime=switch(ext){'jpg'||'jpeg'=>'image/jpeg','png'=>'image/png','webp'=>'image/webp','mp4'=>'video/mp4','mov'=>'video/quicktime','webm'=>'video/webm',_=>'application/octet-stream'};
    final name=file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
    final path='$id/${DateTime.now().microsecondsSinceEpoch}_$name';
    await client.storage.from(bucket).uploadBinary(path,bytes,fileOptions:FileOptions(contentType:mime,upsert:false));
    String? createdMomentId;
    try {
      final row=await client.from('moments').insert({'creator_id':id,'caption':caption.trim(),'media_type':video?'video':'photo','storage_path':path,'mime_type':mime,'file_size_bytes':bytes.length,'visibility':visibility,'soundtrack':soundtrack}).select('id').single();
      final momentId=row['id'] as String;
      createdMomentId=momentId;
      final tags=MomentRules.hashtags(caption); if(tags.isNotEmpty) await client.from('moment_hashtags').insert(tags.map((t)=>{'moment_id':momentId,'tag':t}).toList());
      final names=MomentRules.mentions(caption);
      for(final username in names){ final p=await client.from('profiles').select('id').eq('username',username).maybeSingle(); if(p!=null && p['id']!=id) await client.from('moment_mentions').upsert({'moment_id':momentId,'mentioned_user_id':p['id']},onConflict:'moment_id,mentioned_user_id',ignoreDuplicates:true); }
    } catch (_) { if(createdMomentId!=null){await client.from('moments').delete().eq('id',createdMomentId).eq('creator_id',id);} await client.storage.from(bucket).remove([path]); rethrow; }
  }
  Future<String> signedUrl(String path) => client.storage.from(bucket).createSignedUrl(path,3600);
  Future<void> toggleLike(String id,bool liked) async { if(liked){await client.from('moment_likes').delete().eq('moment_id',id).eq('user_id',uid!);}else{await client.from('moment_likes').insert({'moment_id':id,'user_id':uid!});} }
  Future<void> toggleBookmark(String id,bool saved) async { if(saved){await client.from('moment_bookmarks').delete().eq('moment_id',id).eq('user_id',uid!);}else{await client.from('moment_bookmarks').insert({'moment_id':id,'user_id':uid!});} }
  Future<List<Map<String,dynamic>>> getBookmarks() async { final r=await client.from('moment_bookmarks').select('moment_id,moments!moment_bookmarks_moment_id_fkey(id,creator_id,caption,media_type,storage_path,mime_type,visibility,created_at,like_count,comment_count,share_count,view_count,soundtrack,profiles!moments_creator_id_fkey(id,username,display_name,avatar_path,is_verified))').eq('user_id',uid!).order('created_at',ascending:false).limit(100); return r.where((e)=>e['moments']!=null).map((e)=>(e['moments'] as Map).cast<String,dynamic>()..['is_saved']=true..['is_liked']=false).toList(); }
  Future<List<Map<String,dynamic>>> comments(String id) async { final r=await client.from('moment_comments').select('id,body,created_at,profiles!moment_comments_author_id_fkey(username,display_name,avatar_path)').eq('moment_id',id).order('created_at',ascending:false).limit(100); return r.cast<Map<String,dynamic>>(); }
  Future<void> comment(String id,String body) async { final b=body.trim(); if(b.isEmpty||b.length>1000) throw ArgumentError('Comment must contain 1–1,000 characters.'); await client.from('moment_comments').insert({'moment_id':id,'author_id':uid!,'body':b}); }
  Future<void> report(String id,String reason,String details,{String? creatorId}) async {
    final normalized = reason == 'nudity' ? 'sexual_content' : reason;
    await client.from('content_reports').insert({'reporter_id':uid!,'content_type':'moment','content_id':id,'reported_user_id':creatorId,'reason':normalized,'details':details.trim()});
  }
  Future<void> recordView(String id) async { await client.from('moment_views').upsert({'moment_id':id,'user_id':uid!},onConflict:'moment_id,user_id',ignoreDuplicates:true); }
  Future<void> share(String id) async { await client.from('moment_shares').upsert({'moment_id':id,'user_id':uid!},onConflict:'moment_id,user_id',ignoreDuplicates:true); }
}
