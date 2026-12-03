import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/aircob_ai_service.dart';
import '../domain/aircob_ai_providers.dart';

class AircobAiPage extends ConsumerStatefulWidget {
  const AircobAiPage({super.key, this.initialContext});
  final Map<String, dynamic>? initialContext;

  @override
  ConsumerState<AircobAiPage> createState() => _AircobAiPageState();
}

class _AircobAiPageState extends ConsumerState<AircobAiPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _player = AudioPlayer();
  final _recorder = AudioRecorder();
  final List<Map<String, dynamic>> _messages = [];
  final List<Map<String, dynamic>> _history = [];

  StreamSubscription<AuthState>? _authSubscription;
  String? _accountId;
  int _operationGeneration = 0;
  String? _conversationId;
  String? _audioFilePath;
  String? _recordingPath;
  String? _error;
  String? _notice;
  String? _activeOperation;
  AircobRequestCancellation? _requestCancellation;

  bool _loading = false;
  bool _historyLoading = true;
  bool _backendAvailable = false;
  bool _recording = false;
  bool _contextShared = false;
  bool _cancelReveal = false;
  Duration _recordingDuration = Duration.zero;
  Timer? _recordingTimer;
  final Stopwatch _recordingWatch = Stopwatch();

  @override
  void initState() {
    super.initState();
    final service = ref.read(aircobAiServiceProvider);
    _accountId = service.client.auth.currentUser?.id;
    _authSubscription = service.client.auth.onAuthStateChange.listen((event) {
      final nextId = event.session?.user.id;
      if (nextId == _accountId) return;
      _resetForAccountChange(nextId);
    });
    _checkBackend();
    _loadHistory();
  }

  @override
  void dispose() {
    _operationGeneration++;
    _requestCancellation?.cancel();
    _recordingTimer?.cancel();
    _authSubscription?.cancel();
    _input.dispose();
    _scroll.dispose();
    unawaited(_player.dispose());
    unawaited(_recorder.dispose());
    final unfinishedRecording = _recordingPath;
    if (unfinishedRecording != null) {
      unawaited(File(unfinishedRecording).delete().then<void>((_) {}).catchError((_) {}));
    }
    unawaited(_deleteGeneratedAudio());
    super.dispose();
  }

  Future<void> _resetForAccountChange(String? nextId) async {
    _operationGeneration++;
    _requestCancellation?.cancel();
    _cancelReveal = true;
    _recordingTimer?.cancel();
    try {
      if (_recording) await _recorder.cancel();
      final unfinished = _recordingPath;
      _recordingPath = null;
      if (unfinished != null) {
        try {
          await File(unfinished).delete();
        } catch (_) {}
      }
      await _player.stop();
      await _deleteGeneratedAudio();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _accountId = nextId;
      _conversationId = null;
      _messages.clear();
      _history.clear();
      _loading = false;
      _recording = false;
      _contextShared = false;
      _activeOperation = null;
      _recordingDuration = Duration.zero;
      _historyLoading = nextId != null;
      _error = null;
      _notice = nextId == null
          ? 'Sign in to use Aircob AI.'
          : 'Account changed. Your conversations have been refreshed.';
    });
    if (nextId != null) {
      await _checkBackend();
      await _loadHistory();
    }
  }

  Future<void> _checkBackend() async {
    try {
      final health = await ref.read(aircobAiServiceProvider).health();
      final providers = health['providers'];
      final chatAvailable = health['chatAvailable'] == true ||
          (health['chatAvailable'] == null &&
              (providers is List
                  ? providers.isNotEmpty
                  : providers is Map
                      ? providers.values.any((value) => value == true)
                      : false));
      if (!mounted) return;
      setState(() {
        _backendAvailable = health['status'] == 'ok' && chatAvailable;
        _notice = _backendAvailable
            ? null
            : 'Aircob is online, but no chat-capable AI provider is currently configured.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _backendAvailable = false;
        _notice = e.toString();
      });
    }
  }

  Future<void> _loadHistory() async {
    if (_accountId == null) {
      if (mounted) setState(() => _historyLoading = false);
      return;
    }
    if (mounted) setState(() => _historyLoading = true);
    try {
      final rows = await ref.read(aircobAiServiceProvider).conversations();
      if (!mounted || _accountId !=
          ref.read(aircobAiServiceProvider).client.auth.currentUser?.id) {
        return;
      }
      setState(() {
        _history
          ..clear()
          ..addAll(rows);
        _historyLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _historyLoading = false;
        _error = e.toString();
      });
    }
  }

  void _newConversation() {
    _operationGeneration++;
    _requestCancellation?.cancel();
    if (_recording) _cancelRecording();
    unawaited(_player.stop());
    _cancelReveal = true;
    setState(() {
      _conversationId = null;
      _messages.clear();
      _error = null;
      _notice = null;
      _loading = false;
      _activeOperation = null;
      _contextShared = false;
    });
    _input.clear();
  }

  Future<void> _openConversation(String id) async {
    _operationGeneration++;
    if (_recording) await _cancelRecording();
    if (_loading) _cancelCurrentOperation();
    setState(() {
      _conversationId = id;
      _messages.clear();
      _loading = true;
      _error = null;
      _notice = null;
    });
    try {
      final rows = await ref.read(aircobAiServiceProvider).messages(id);
      if (!mounted || _conversationId != id) return;
      setState(() {
        _messages.addAll(rows.map((row) => {
              'role': row['role'],
              'content': row['content'],
              'provider': row['provider'],
              'model': row['model'],
              'fallbackUsed': row['fallback_used'] == true,
              'clientRequestId': row['client_request_id'],
              'createdAt': row['created_at'],
            }));
      });
      _scrollToBottom();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showHistory() async {
    await _loadHistory();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .76,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Your conversations',
                        style: TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Start a new conversation',
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        _newConversation();
                      },
                      icon: const Icon(Icons.add_comment_outlined),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _historyLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _history.isEmpty
                        ? const Center(
                            child: Text('Your saved conversations will appear here.'))
                        : ListView.separated(
                            itemCount: _history.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1, indent: 68),
                            itemBuilder: (context, index) {
                              final row = _history[index];
                              final id = row['id']?.toString() ?? '';
                              final title =
                                  row['title']?.toString() ?? 'New conversation';
                              return ListTile(
                                leading: const CircleAvatar(
                                  child: Icon(Icons.auto_awesome_outlined),
                                ),
                                title: Text(title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  _formatDate(row['updated_at']),
                                  maxLines: 1,
                                ),
                                selected: id == _conversationId,
                                onTap: id.isEmpty
                                    ? null
                                    : () {
                                        Navigator.pop(sheetContext);
                                        _openConversation(id);
                                      },
                                trailing: PopupMenuButton<String>(
                                  tooltip: 'Conversation actions',
                                  onSelected: (action) {
                                    if (action == 'rename') {
                                      _renameConversation(row);
                                    } else if (action == 'delete') {
                                      _deleteConversation(row);
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'rename',
                                      child: ListTile(
                                        dense: true,
                                        leading: Icon(Icons.edit_outlined),
                                        title: Text('Rename'),
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: ListTile(
                                        dense: true,
                                        leading: Icon(Icons.delete_outline),
                                        title: Text('Delete'),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _renameConversation(Map<String, dynamic> row) async {
    final id = row['id']?.toString() ?? '';
    final controller =
        TextEditingController(text: row['title']?.toString() ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename conversation'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Give this conversation a name',
          ),
          onSubmitted: (value) =>
              Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty || id.isEmpty) return;
    try {
      await ref
          .read(aircobAiServiceProvider)
          .renameConversation(id, title);
      if (!mounted) return;
      setState(() {
        final index = _history.indexWhere((item) => item['id'] == id);
        if (index >= 0) _history[index]['title'] = title;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _deleteConversation(Map<String, dynamic> row) async {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete conversation?'),
        content: const Text(
          'This permanently deletes this Aircob conversation and its messages from your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (id == _conversationId && _loading) {
      _operationGeneration++;
      _cancelCurrentOperation();
    }
    try {
      await ref.read(aircobAiServiceProvider).deleteConversation(id);
      if (!mounted) return;
      setState(() {
        _history.removeWhere((item) => item['id'] == id);
        if (_conversationId == id) {
          _conversationId = null;
          _messages.clear();
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<bool> _confirmContextShare() async {
    final contextData = widget.initialContext;
    final excerpt = contextData?['text']?.toString() ?? '';
    if (contextData?['consent'] != true ||
        _contextShared ||
        excerpt.trim().isEmpty) {
      return false;
    }
    if (!mounted) return false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.privacy_tip_outlined),
        title: const Text('Share this private excerpt?'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Only the excerpt shown below will be sent to Aircob AI and its configured AI provider for this request. It will not grant ongoing access to your private chat.',
              ),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 180),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(dialogContext)
                      .colorScheme
                      .surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(excerpt),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Do not share'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Share once'),
          ),
        ],
      ),
    );
    return approved == true;
  }

  Future<void> _send({String? suggestion, String? clientRequestId}) async {
    final text = (suggestion ?? _input.text).trim();
    if (text.isEmpty || _loading || _recording) return;
    if (!_backendAvailable) {
      await _checkBackend();
      if (!_backendAvailable) {
        setState(() => _error =
            'Aircob AI services are currently unavailable. Your message has not been sent. Please try again later.');
        return;
      }
    }

    bool shareContext = false;
    if (!_contextShared &&
        widget.initialContext?['consent'] == true &&
        (widget.initialContext?['text']?.toString().trim().isNotEmpty ?? false)) {
      shareContext = await _confirmContextShare();
      if (!shareContext) {
        if (mounted) {
          setState(() =>
              _notice = 'Your private chat excerpt was not shared.');
        }
      }
    }

    _input.clear();
    final requestId = clientRequestId ?? Uuid().v4();
    final userMessage = <String, dynamic>{
      'role': 'user',
      'content': text,
      'clientRequestId': requestId,
      'createdAt': DateTime.now().toIso8601String(),
    };
    final assistantMessage = <String, dynamic>{
      'role': 'assistant',
      'content': '',
      'createdAt': DateTime.now().toIso8601String(),
    };
    setState(() {
      _messages
        ..add(userMessage)
        ..add(assistantMessage);
      _loading = true;
      _error = null;
      _notice = null;
      _activeOperation = 'Aircob is connecting to an AI provider';
      _cancelReveal = false;
    });
    _scrollToBottom();

    final operationId = ++_operationGeneration;
    final cancellation = AircobRequestCancellation();
    _requestCancellation = cancellation;
    String? temporaryGrant;
    try {
      final service = ref.read(aircobAiServiceProvider);
      if (shareContext) {
        final privateConversationId =
            widget.initialContext?['conversationId']?.toString();
        if (privateConversationId == null || privateConversationId.isEmpty) {
          throw const AircobApiException(
              'The selected private conversation could not be verified.');
        }
        temporaryGrant =
            await service.grantConversationContext(privateConversationId);
      }

      String? requestContextText;
      String? requestContextConversationId;

      if (shareContext && widget.initialContext != null) {
        final context = widget.initialContext!;
        requestContextText = context['text']?.toString();
        requestContextConversationId =
            context['conversationId']?.toString();
      }

      final result = await service.sendStreaming(
        text,
        conversationId: _conversationId,
        contextGrantId: temporaryGrant,
        contextText: requestContextText,
        contextConversationId: requestContextConversationId,
        clientRequestId: requestId,
        cancellation: cancellation,
        onDelta: (delta) {
          if (!mounted || _cancelReveal || operationId != _operationGeneration) return;
          setState(() {
            assistantMessage['content'] =
                '${assistantMessage['content'] ?? ''}$delta';
            _activeOperation = 'Aircob is responding';
          });
          _scrollToBottom(animated: false);
        },
      );
      if (!mounted || operationId != _operationGeneration) return;
      _conversationId =
          result['conversationId']?.toString() ?? _conversationId;
      if (shareContext) _contextShared = true;
      assistantMessage['provider'] = result['provider'];
      assistantMessage['model'] = result['model'];
      assistantMessage['fallbackUsed'] = result['fallbackUsed'] == true;
      if (!mounted) return;
      setState(() {});
      if (result['fallbackUsed'] == true && mounted) {
        setState(() {
          _notice =
              'Aircob switched to an available backup AI service to complete this response.';
        });
      }
      await _loadHistory();
    } catch (e) {
      if (mounted && operationId == _operationGeneration) {
        final partial = assistantMessage['content']?.toString() ?? '';
        setState(() {
          if (partial.isEmpty) {
            _messages.remove(assistantMessage);
          } else {
            assistantMessage['interrupted'] = true;
          }
          final message = cancellation.isCancelled
              ? 'Response stopped. The partial text above was not saved; retry to generate the complete answer.'
              : _friendlyError(e);
          _error = cancellation.isCancelled ? null : message;
          _messages.add({'role': 'system', 'content': message});
          _notice = cancellation.isCancelled ? 'Request cancelled.' : null;
        });
      }
    } finally {
      if (temporaryGrant != null) {
        try {
          await ref
              .read(aircobAiServiceProvider)
              .revokeGrant(temporaryGrant);
        } catch (_) {
          // The grant is short-lived and expires automatically.
        }
      }
      if (identical(_requestCancellation, cancellation)) {
        _requestCancellation = null;
      }
      if (mounted && operationId == _operationGeneration) {
        setState(() {
          _loading = false;
          _activeOperation = null;
        });
        _scrollToBottom();
      }
    }
  }

  String _friendlyError(Object error) {
    if (error is AircobApiException) {
      if (error.isRateLimited) {
        return 'Aircob has reached a usage or safety limit. Your conversation is still here; please try again later.';
      }
      if (error.isUnavailable) {
        return 'Aircob cannot reach an available AI provider right now. Your message is saved, but no answer was generated.';
      }
      if (error.isUnauthorized) {
        return 'Your Connectly session expired. Sign in again to continue.';
      }
      return error.message;
    }
    return 'Something interrupted this request. Please check your connection and try again.';
  }

  void _cancelCurrentOperation() {
    _cancelReveal = true;
    _requestCancellation?.cancel();
    if (_recording) {
      _cancelRecording();
    }
    if (mounted) {
      setState(() {
        _loading = false;
        _activeOperation = null;
        _notice = 'Stopped the current Aircob operation.';
      });
    }
  }

  Future<void> _pickMedia(String kind) async {
    if (_loading || _recording) return;
    final type = switch (kind) {
      'image' => FileType.image,
      'audio' => FileType.audio,
      _ => FileType.custom,
    };
    final extensions = kind == 'document'
        ? ['pdf', 'docx', 'txt', 'md', 'csv', 'json']
        : null;
    final picked = await FilePicker.platform.pickFiles(
      type: type,
      allowedExtensions: extensions,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final file = picked.files.single;
    const maxBytes = 12000000;
    if (file.size > maxBytes) {
      setState(() => _error =
          'This file is ${(file.size / (1024 * 1024)).toStringAsFixed(1)} MB. The current Aircob upload limit is 12 MB.');
      return;
    }
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() => _error =
          'Connectly could not read this file. Please choose it again.');
      return;
    }

    final approved = await _confirmUpload(file, kind, bytes);
    if (approved != true || !mounted) return;
    final operationId = ++_operationGeneration;
    final cancellation = AircobRequestCancellation();
    _requestCancellation = cancellation;
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
      _activeOperation = switch (kind) {
        'image' => 'Analysing image',
        'document' => 'Reading document',
        _ => 'Processing audio',
      };
      if (kind == 'image') {
        _messages.add({
          'role': 'user',
          'content': 'Shared ${file.name}',
          'attachmentBytes': bytes,
          'attachmentName': file.name,
        });
      } else {
        _messages.add({
          'role': 'user',
          'content': 'Shared ${file.name}',
          'attachmentName': file.name,
        });
      }
    });
    _scrollToBottom();

    try {
      final service = ref.read(aircobAiServiceProvider);
      late Map<String, dynamic> result;
      if (kind == 'image') {
        final mime = _imageMime(file.extension);
        result = await service.understandImage(
          bytes,
          file.name,
          mime,
          conversationId: _conversationId,
          cancellation: cancellation,
        );
        if (!mounted || operationId != _operationGeneration) return;
        _conversationId =
            result['conversationId']?.toString() ?? _conversationId;
        _addAssistantResult(
          result['description']?.toString() ??
              'I could not describe that image.',
          result,
        );
      } else if (kind == 'document') {
        final ext = (file.extension ?? '').toLowerCase();
        final mime = switch (ext) {
          'pdf' => 'application/pdf',
          'docx' =>
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'csv' => 'text/csv',
          'json' => 'application/json',
          'md' => 'text/markdown',
          _ => 'text/plain',
        };
        result = await service.understandDocument(
          bytes,
          file.name,
          mime,
          conversationId: _conversationId,
          cancellation: cancellation,
        );
        if (!mounted || operationId != _operationGeneration) return;
        _conversationId =
            result['conversationId']?.toString() ?? _conversationId;
        _addAssistantResult(
          result['result']?.toString() ??
              'I could not extract a readable result from that document.',
          result,
        );
      } else {
        final ext = (file.extension ?? 'm4a').toLowerCase();
        final mime = switch (ext) {
          'wav' => 'audio/wav',
          'mp3' => 'audio/mpeg',
          'ogg' => 'audio/ogg',
          'webm' => 'audio/webm',
          'flac' => 'audio/flac',
          _ => 'audio/mp4',
        };
        result = await service.voiceConversation(
          bytes,
          file.name,
          mime,
          conversationId: _conversationId,
          cancellation: cancellation,
        );
        if (!mounted || operationId != _operationGeneration) return;
        _conversationId =
            result['conversationId']?.toString() ?? _conversationId;
        final transcript = result['transcript']?.toString() ?? '';
        final reply = result['reply']?.toString() ?? '';
        _messages.add({
          'role': 'user',
          'content': transcript.isEmpty
              ? 'Audio uploaded — no transcript was returned.'
              : transcript,
          'transcription': true,
          'provider': result['transcriptionProvider'],
          'fallbackUsed': result['transcriptionFallbackUsed'] == true,
        });
        _addAssistantResult(reply, result);
        if (result['audioBase64'] is String &&
            (result['audioBase64'] as String).isNotEmpty) {
          await _playBase64Audio(result['audioBase64']);
        } else {
          _notice = 'Aircob replied in text. Speech playback is unavailable right now.';
        }
      }
      await _loadHistory();
    } catch (e) {
      if (mounted && operationId == _operationGeneration) {
        if (cancellation.isCancelled) {
          setState(() => _notice = 'Upload or processing cancelled.');
        } else {
          setState(() => _error = _friendlyError(e));
        }
      }
    } finally {
      if (identical(_requestCancellation, cancellation)) {
        _requestCancellation = null;
      }
      if (mounted && operationId == _operationGeneration) {
        setState(() {
          _loading = false;
          _activeOperation = null;
        });
        _scrollToBottom();
      }
    }
  }

  Future<bool?> _confirmUpload(
      PlatformFile file, String kind, Uint8List bytes) {
    final theme = Theme.of(context);
    final typeName = switch (kind) {
      'image' => 'image',
      'document' => 'document',
      _ => 'audio recording',
    };
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(switch (kind) {
          'image' => Icons.image_outlined,
          'document' => Icons.description_outlined,
          _ => Icons.audio_file_outlined,
        }),
        title: Text('Share this $typeName with Aircob?'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (kind == 'image')
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    bytes,
                    height: 150,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox(
                      height: 80,
                      child: Center(child: Icon(Icons.broken_image_outlined)),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Text(file.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                '${(file.size / 1024).toStringAsFixed(0)} KB · ${file.extension?.toUpperCase() ?? 'FILE'}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              const Text(
                'The selected file will be sent to Connectly AI Core and may be processed by its configured AI providers. Do not share sensitive content unless you are comfortable with that processing.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Share once'),
          ),
        ],
      ),
    );
  }

  String _imageMime(String? extension) => switch (extension?.toLowerCase()) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/jpeg',
      };

  void _addAssistantResult(String content, Map<String, dynamic> result) {
    _messages.add({
      'role': 'assistant',
      'content': content,
      'provider': result['provider'],
      'model': result['model'],
      'fallbackUsed': result['fallbackUsed'] == true,
      'createdAt': DateTime.now().toIso8601String(),
    });
    if (result['fallbackUsed'] == true) {
      _notice =
          'Aircob used a backup AI service because its preferred route was unavailable.';
    }
  }

  Future<void> _toggleRecording() async {
    if (_loading) return;
    if (!_recording) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.mic_none_rounded),
          title: const Text('Start a voice conversation?'),
          content: const Text(
            'Connectly will record audio from your microphone. When you send it, the recording will be sent to Connectly AI Core for transcription and an Aircob response. You can cancel before sending.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('I agree — record'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
      try {
        final hasPermission = await _recorder.hasPermission();
        if (!hasPermission) {
          setState(() => _error =
              'Microphone permission was not granted. Enable it in system settings to use voice conversations.');
          return;
        }
        final directory = await getTemporaryDirectory();
        _recordingPath =
            '${directory.path}/aircob_record_${DateTime.now().microsecondsSinceEpoch}.m4a';
        await _recorder.start(
          const RecordConfig(encoder: AudioEncoder.aacLc),
          path: _recordingPath!,
        );
        _recordingWatch
          ..reset()
          ..start();
        _recordingTimer?.cancel();
        _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) {
            setState(() => _recordingDuration = _recordingWatch.elapsed);
          }
        });
        setState(() {
          _recording = true;
          _recordingDuration = Duration.zero;
          _error = null;
          _notice = 'Recording stays on this device until you choose to send it.';
        });
      } catch (e) {
        if (mounted) setState(() => _error = 'Microphone unavailable: $e');
      }
      return;
    }
    await _stopRecordingAndSend();
  }

  Future<void> _stopRecordingAndSend() async {
    String? path;
    try {
      path = await _recorder.stop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not stop recording: $e');
    }
    _recordingWatch.stop();
    _recordingTimer?.cancel();
    if (mounted) {
      setState(() {
        _recording = false;
        _loading = true;
        _activeOperation = 'Transcribing your voice';
      });
    }
    if (path == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    await _sendRecordedFile(path);
  }

  Future<void> _sendRecordedFile(String path) async {
    final operationId = ++_operationGeneration;
    final cancellation = AircobRequestCancellation();
    _requestCancellation = cancellation;
    try {
      final bytes = await File(path).readAsBytes();
      if (bytes.length > 12 * 1024 * 1024) {
        throw const AircobApiException(
            'This recording exceeds the 12 MB upload limit.');
      }
      final result = await ref.read(aircobAiServiceProvider).voiceConversation(
            bytes,
            'voice.m4a',
            'audio/mp4',
            conversationId: _conversationId,
            cancellation: cancellation,
          );
      if (!mounted || operationId != _operationGeneration) return;
      _conversationId =
          result['conversationId']?.toString() ?? _conversationId;
      final transcript = result['transcript']?.toString() ?? '';
      _messages.add({
        'role': 'user',
        'content': transcript.isEmpty
            ? 'No speech could be recognized in this recording.'
            : transcript,
        'transcription': true,
        'provider': result['transcriptionProvider'],
        'fallbackUsed': result['transcriptionFallbackUsed'] == true,
      });
      _addAssistantResult(result['reply']?.toString() ?? '', result);
      if (result['audioBase64'] is String &&
          (result['audioBase64'] as String).isNotEmpty) {
        await _playBase64Audio(result['audioBase64']);
      } else {
        _notice = 'Aircob replied in text. Speech playback is unavailable right now.';
      }
      await _loadHistory();
    } catch (e) {
      if (mounted && operationId == _operationGeneration) {
        setState(() => _error = _friendlyError(e));
      }
    } finally {
      if (identical(_requestCancellation, cancellation)) {
        _requestCancellation = null;
      }
      _recordingPath = null;
      try {
        await File(path).delete();
      } catch (_) {}
      if (mounted && operationId == _operationGeneration) {
        setState(() {
          _loading = false;
          _activeOperation = null;
        });
        _scrollToBottom();
      }
    }
  }

  Future<void> _cancelRecording() async {
    _recordingTimer?.cancel();
    _recordingWatch.stop();
    try {
      await _recorder.cancel();
    } catch (_) {}
    final path = _recordingPath;
    _recordingPath = null;
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _recording = false;
        _recordingDuration = Duration.zero;
        _notice = 'Recording discarded. Nothing was sent to Aircob.';
      });
    }
  }

  Future<void> _playBase64Audio(dynamic audioValue) async {
    if (audioValue is! String || audioValue.isEmpty) return;
    try {
      final bytes = base64Decode(audioValue);
      await _playAudioBytes(bytes, 'aircob_voice');
    } catch (_) {
      if (mounted) {
        setState(() => _notice =
            'Aircob replied with text. Speech playback was unavailable.');
      }
    }
  }

  Future<void> _speak(String text) async {
    if (text.trim().isEmpty) return;
    final operationId = ++_operationGeneration;
    final cancellation = AircobRequestCancellation();
    _requestCancellation = cancellation;
    try {
      setState(() {
        _loading = true;
        _activeOperation = 'Preparing speech';
        _error = null;
      });
      final bytes = await ref
          .read(aircobAiServiceProvider)
          .speech(text, cancellation: cancellation);
      if (!mounted || operationId != _operationGeneration) return;
      await _playAudioBytes(bytes, 'aircob_speech');
    } catch (e) {
      if (mounted && operationId == _operationGeneration) {
        setState(() => _error = _friendlyError(e));
      }
    } finally {
      if (identical(_requestCancellation, cancellation)) {
        _requestCancellation = null;
      }
      if (mounted && operationId == _operationGeneration) {
        setState(() {
          _loading = false;
          _activeOperation = null;
        });
      }
    }
  }

  Future<void> _playAudioBytes(Uint8List bytes, String prefix) async {
    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}/${prefix}_${DateTime.now().microsecondsSinceEpoch}.mp3';
    await File(path).writeAsBytes(bytes, flush: true);
    final oldPath = _audioFilePath;
    _audioFilePath = path;
    await _player.setFilePath(path);
    unawaited(_player.play());
    if (oldPath != null && oldPath != path) {
      try {
        await File(oldPath).delete();
      } catch (_) {}
    }
  }

  Future<void> _deleteGeneratedAudio() async {
    final path = _audioFilePath;
    _audioFilePath = null;
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  void _scrollToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (animated) {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  String _formatDate(dynamic value) {
    if (value == null) return 'Saved conversation';
    final date = DateTime.tryParse(value.toString())?.toLocal();
    if (date == null) return 'Saved conversation';
    final now = DateTime.now();
    if (date.year == now.year && date.month == now.month && date.day == now.day) {
      return 'Today · ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    }
    return '${date.day}/${date.month}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: Image.asset(
                'assets/brand/aircob_ai.png',
                width: 42,
                height: 42,
                fit: BoxFit.cover,
                semanticLabel: 'Aircob AI companion',
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Aircob AI',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  Text('My Best Companion',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.normal)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Conversation history',
            onPressed: _showHistory,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'Provider and usage controls',
            onPressed: _showBudgets,
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            tooltip: 'New conversation',
            onPressed: _newConversation,
            icon: const Icon(Icons.add_comment_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!_backendAvailable || _notice != null)
            _StatusBanner(
              text: _notice ??
                  'Aircob AI is currently unavailable. You can still review saved conversations.',
              isError: !_backendAvailable,
              onRetry: _checkBackend,
            ),
          if (_loading && _messages.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_activeOperation ?? 'Aircob is working…')),
                  TextButton(onPressed: _cancelCurrentOperation, child: const Text('Stop')),
                ],
              ),
            ),
          if (_error != null)
            _StatusBanner(
              text: _error!,
              isError: true,
              onRetry: _checkBackend,
              onClose: () => setState(() => _error = null),
            ),
          Expanded(
            child: _messages.isEmpty
                ? _WelcomeView(
                    backendAvailable: _backendAvailable,
                    onSuggestion: (text) => unawaited(_send(suggestion: text)),
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 920),
                      child: ListView.builder(
                        controller: _scroll,
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? 28 : 14,
                          vertical: 18,
                        ),
                        itemCount: _messages.length + (_loading ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == _messages.length) {
                            return _ThinkingIndicator(
                              label: _activeOperation ?? 'Aircob is thinking',
                              onStop: _cancelCurrentOperation,
                            );
                          }
                          return _MessageBubble(
                            message: _messages[index],
                            onSpeak: _speak,
                            onRetry: _retryLast,
                          );
                        },
                      ),
                    ),
                  ),
          ),
          if (_recording) _RecordingBar(
            duration: _recordingDuration,
            onDiscard: _cancelRecording,
            onSend: _stopRecordingAndSend,
          ),
          _Composer(
            controller: _input,
            loading: _loading,
            recording: _recording,
            player: _player,
            onSend: () => _send(),
            onPickImage: () => _pickMedia('image'),
            onPickDocument: () => _pickMedia('document'),
            onPickAudio: () => _pickMedia('audio'),
            onRecord: _toggleRecording,
            onCancel: _cancelCurrentOperation,
          ),
        ],
      ),
    );
  }

  Future<void> _retryLast() async {
    if (_loading) return;
    final lastUser = _messages.lastWhere(
      (message) => message['role'] == 'user',
      orElse: () => <String, dynamic>{},
    );
    final text = lastUser['content']?.toString();
    final requestId = lastUser['clientRequestId']?.toString();
    if (text == null || text.isEmpty) return;
    if (_messages.isNotEmpty && _messages.last['role'] == 'system') {
      _messages.removeLast();
    }
    if (_messages.isNotEmpty &&
        _messages.last['role'] == 'assistant' &&
        _messages.last['interrupted'] == true) {
      _messages.removeLast();
    }
    if (_messages.isNotEmpty && _messages.last['role'] == 'user') {
      _messages.removeLast();
    }
    await _send(suggestion: text, clientRequestId: requestId);
  }

  Future<void> _showBudgets() async {
    try {
      final service = ref.read(aircobAiServiceProvider);
      final rows = (await service.budgets()).toList();
      const providers = <String, String>{
        'gemini': 'Gemini · visual intelligence',
        'groq': 'Groq · fast conversation and speech',
        'cloudflare-workers-ai': 'Cloudflare · lightweight tasks and voice',
        'openrouter': 'OpenRouter · alternative model fallback',
      };
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, update) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Aircob provider controls',
                      style:
                          TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose which configured AI services Aircob may use. Server-side daily and monthly safety caps still apply.',
                  ),
                  const SizedBox(height: 12),
                  ...providers.entries.map((entry) {
                    final row = rows
                        .where((item) => item['provider'] == entry.key)
                        .firstOrNull;
                    final enabled = row?['enabled'] != false;
                    return SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.value),
                      subtitle: Text(row == null
                          ? 'Using safe server defaults'
                          : 'Daily request cap: ${row['daily_request_limit']}'),
                      value: enabled,
                      onChanged: (value) async {
                        try {
                          await service.saveBudget(
                            provider: entry.key,
                            enabled: value,
                            dailyRequestLimit:
                                (row?['daily_request_limit'] as num?)
                                        ?.toInt() ??
                                    30,
                            dailyCostLimitUsd:
                                (row?['daily_cost_limit_usd'] as num?)
                                        ?.toDouble() ??
                                    0.02,
                            monthlyCostLimitUsd:
                                (row?['monthly_cost_limit_usd'] as num?)
                                        ?.toDouble() ??
                                    0.5,
                          );
                          final refreshed = await service.budgets();
                          rows
                            ..clear()
                            ..addAll(refreshed);
                          update(() {});
                        } catch (e) {
                          if (mounted) setState(() => _error = e.toString());
                        }
                      },
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    }
  }
}

class _WelcomeView extends StatelessWidget {
  const _WelcomeView({
    required this.backendAvailable,
    required this.onSuggestion,
  });
  final bool backendAvailable;
  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/brand/aircob_ai.png',
                height: 160,
                fit: BoxFit.contain,
                semanticLabel: 'Aircob AI mascot',
              ),
              const SizedBox(height: 14),
              Text(
                'Hey! I’m Aircob 👷',
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Your creative builder companion. Ask a question, share a file, or talk through an idea.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                alignment: WrapAlignment.center,
                children: [
                  'Help me write something',
                  'Explain a difficult topic',
                  'Summarize this for me',
                  'Give me creative ideas',
                ]
                    .map((text) => ActionChip(
                          label: Text(text),
                          onPressed: backendAvailable
                              ? () => onSuggestion(text)
                              : null,
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.onSpeak,
    required this.onRetry,
  });
  final Map<String, dynamic> message;
  final ValueChanged<String> onSpeak;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final role = message['role']?.toString() ?? 'assistant';
    final mine = role == 'user';
    final system = role == 'system';
    final content = message['content']?.toString() ?? '';
    final attachment = message['attachmentBytes'];
    if (!mine && !system && content.isEmpty && message['interrupted'] != true) {
      return const SizedBox.shrink();
    }
    final provider = message['provider']?.toString();
    final fallback = message['fallbackUsed'] == true;

    if (system) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Card(
          color: theme.colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.info_outline,
                    color: theme.colorScheme.onErrorContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(content,
                      style: TextStyle(
                          color: theme.colorScheme.onErrorContainer)),
                ),
                IconButton(
                  tooltip: 'Retry last message',
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(MediaQuery.sizeOf(context).width * .86, 720).toDouble(),
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(15, 12, 12, 8),
          decoration: BoxDecoration(
            color: mine
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(mine ? 20 : 5),
              bottomRight: Radius.circular(mine ? 5 : 20),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message['attachmentName'] != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '📎 ${message['attachmentName']}',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              if (attachment is Uint8List)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    attachment,
                    width: 240,
                    height: 180,
                    fit: BoxFit.contain,
                  ),
                ),
              if (message['interrupted'] == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'INTERRUPTED · PARTIAL TEXT NOT SAVED',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              if (message['transcription'] == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    message['provider'] == null
                        ? 'TRANSCRIPTION'
                        : 'TRANSCRIPTION · ${message['fallbackUsed'] == true ? 'BACKUP ROUTE' : message['provider']}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              if (content.isNotEmpty)
                SelectableText.rich(
                  TextSpan(
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.48),
                    children: _formatInline(content,
                        theme.colorScheme.onSurface),
                  ),
                ),
              if (!mine && content.isNotEmpty) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (provider != null)
                      Expanded(
                        child: Text(
                          fallback
                              ? 'Backup route · $provider'
                              : 'Answered by $provider',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    IconButton(
                      tooltip: 'Read response aloud',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onSpeak(content),
                      icon: const Icon(Icons.volume_up_rounded, size: 19),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<InlineSpan> _formatInline(String text, Color color) {
    final spans = <InlineSpan>[];
    final expression = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\*[^*]+\*)');
    var start = 0;
    for (final match in expression.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**')) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ));
      } else if (token.startsWith('`')) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: TextStyle(
            fontFamily: 'monospace',
            backgroundColor: color.withValues(alpha: .08),
          ),
        ));
      } else {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: const TextStyle(fontStyle: FontStyle.italic),
        ));
      }
      start = match.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return spans;
  }
}

class _ThinkingIndicator extends StatelessWidget {
  const _ThinkingIndicator({required this.label, required this.onStop});
  final String label;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(label),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Stop request',
                visualDensity: VisualDensity.compact,
                onPressed: onStop,
                icon: const Icon(Icons.stop_circle_outlined),
              ),
            ],
          ),
        ),
      );
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.text,
    required this.isError,
    required this.onRetry,
    this.onClose,
  });
  final String text;
  final bool isError;
  final VoidCallback onRetry;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: isError ? scheme.errorContainer : scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          children: [
            Icon(
              isError ? Icons.cloud_off_outlined : Icons.info_outline,
              size: 19,
              color: isError ? scheme.onErrorContainer : scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12,
                  color: isError
                      ? scheme.onErrorContainer
                      : scheme.onSecondaryContainer,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Check AI service status',
              visualDensity: VisualDensity.compact,
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 19),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'Dismiss message',
                visualDensity: VisualDensity.compact,
                onPressed: onClose,
                icon: const Icon(Icons.close, size: 18),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecordingBar extends StatelessWidget {
  const _RecordingBar({
    required this.duration,
    required this.onDiscard,
    required this.onSend,
  });
  final Duration duration;
  final VoidCallback onDiscard;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Theme.of(context).colorScheme.errorContainer,
      child: Row(
        children: [
          const Icon(Icons.fiber_manual_record, color: Colors.red, size: 13),
          const SizedBox(width: 9),
          Text('Recording  $minutes:$seconds',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const Spacer(),
          TextButton.icon(
            onPressed: onDiscard,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Discard'),
          ),
          FilledButton.icon(
            onPressed: onSend,
            icon: const Icon(Icons.send),
            label: const Text('Send'),
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.loading,
    required this.recording,
    required this.player,
    required this.onSend,
    required this.onPickImage,
    required this.onPickDocument,
    required this.onPickAudio,
    required this.onRecord,
    required this.onCancel,
  });
  final TextEditingController controller;
  final bool loading;
  final bool recording;
  final AudioPlayer player;
  final VoidCallback onSend;
  final VoidCallback onPickImage;
  final VoidCallback onPickDocument;
  final VoidCallback onPickAudio;
  final VoidCallback onRecord;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                StreamBuilder<PlayerState>(
                  stream: player.playerStateStream,
                  builder: (context, snapshot) {
                    final state = snapshot.data;
                    if (state == null ||
                        state.processingState == ProcessingState.idle) {
                      return const SizedBox.shrink();
                    }
                    return _PlaybackControls(player: player);
                  },
                ),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Attach image',
                      onPressed: loading || recording ? null : onPickImage,
                      icon: const Icon(Icons.image_outlined),
                    ),
                    IconButton(
                      tooltip: 'Attach document',
                      onPressed: loading || recording ? null : onPickDocument,
                      icon: const Icon(Icons.description_outlined),
                    ),
                    IconButton(
                      tooltip: 'Transcribe audio file',
                      onPressed: loading || recording ? null : onPickAudio,
                      icon: const Icon(Icons.audio_file_outlined),
                    ),
                    IconButton(
                      tooltip: recording
                          ? 'Stop and review recording'
                          : 'Record a voice conversation',
                      onPressed: loading ? null : onRecord,
                      icon: Icon(
                        recording ? Icons.stop_circle : Icons.mic_none_rounded,
                        color: recording ? theme.colorScheme.error : null,
                      ),
                    ),
                    const Spacer(),
                    if (loading)
                      TextButton.icon(
                        onPressed: onCancel,
                        icon: const Icon(Icons.stop_rounded),
                        label: const Text('Stop'),
                      ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Semantics(
                        label: 'Message Aircob AI',
                        textField: true,
                        child: TextField(
                          controller: controller,
                          enabled: !loading && !recording,
                          minLines: 1,
                          maxLines: 6,
                          textCapitalization: TextCapitalization.sentences,
                          keyboardType: TextInputType.multiline,
                          onSubmitted: (_) => onSend(),
                          decoration: InputDecoration(
                            hintText: 'Message Aircob…',
                            filled: true,
                            fillColor:
                                theme.colorScheme.surfaceContainerHighest,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(26),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Send message',
                      onPressed: loading || recording ? null : onSend,
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaybackControls extends StatelessWidget {
  const _PlaybackControls({required this.player});
  final AudioPlayer player;

  String _time(Duration? duration) {
    if (duration == null) return '0:00';
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: StreamBuilder<Duration>(
        stream: player.positionStream,
        builder: (context, snapshot) {
          final position = snapshot.data ?? Duration.zero;
          final duration = player.duration ?? Duration.zero;
          final maxMs = math.max(1, duration.inMilliseconds);
          final value = position.inMilliseconds
              .clamp(0, maxMs)
              .toDouble();
          return Row(
            children: [
              IconButton(
                tooltip: player.playing ? 'Pause speech' : 'Resume speech',
                onPressed: () {
                  if (player.playing) {
                    player.pause();
                  } else {
                    if (player.processingState == ProcessingState.completed) {
                      player.seek(Duration.zero);
                    }
                    player.play();
                  }
                },
                icon: Icon(player.playing
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded),
              ),
              Text(_time(position),
                  style: theme.textTheme.labelSmall),
              Expanded(
                child: Slider(
                  value: value,
                  min: 0,
                  max: maxMs.toDouble(),
                  onChanged: duration == Duration.zero
                      ? null
                      : (value) => player.seek(
                            Duration(milliseconds: value.round()),
                          ),
                ),
              ),
              Text(_time(duration), style: theme.textTheme.labelSmall),
              PopupMenuButton<double>(
                tooltip: 'Playback speed',
                initialValue: player.speed,
                onSelected: player.setSpeed,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: .75, child: Text('0.75×')),
                  PopupMenuItem(value: 1, child: Text('1×')),
                  PopupMenuItem(value: 1.25, child: Text('1.25×')),
                  PopupMenuItem(value: 1.5, child: Text('1.5×')),
                  PopupMenuItem(value: 2, child: Text('2×')),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text('${player.speed}×',
                      style: theme.textTheme.labelSmall),
                ),
              ),
              IconButton(
                tooltip: 'Stop speech',
                onPressed: player.stop,
                icon: const Icon(Icons.stop_rounded),
              ),
            ],
          );
        },
      ),
    );
  }
}

extension _AircobFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
