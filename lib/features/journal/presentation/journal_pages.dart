import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill_extensions/flutter_quill_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';

import '../../../design_system/layout/connectly_scaffold.dart';
import '../data/journal_export_service.dart';
import '../data/journal_providers.dart';
import '../data/journal_repository.dart';
import '../data/journal_startup_service.dart';
import '../domain/journal_models.dart';
import 'journal_table_embed.dart';

class JournalStartupGate extends StatefulWidget {
  const JournalStartupGate({super.key, required this.child});

  final Widget child;

  @override
  State<JournalStartupGate> createState() => _JournalStartupGateState();
}

class _JournalStartupGateState extends State<JournalStartupGate> {
  late Future<void> _ready;

  @override
  void initState() {
    super.initState();
    _ready = JournalStartupService.ensureReady();
  }

  void _retry() {
    setState(() {
      _ready = JournalStartupService.ensureReady();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Journal & Documents')),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Journal could not be prepared safely.'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _retry,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }

        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(title: const Text('Journal & Documents')),
            body: const Center(
              child: CircularProgressIndicator(),
            ),
          );
        }

        return widget.child;
      },
    );
  }
}

class JournalHomePage extends ConsumerStatefulWidget {
  const JournalHomePage({super.key});
  @override
  ConsumerState<JournalHomePage> createState() => _JournalHomePageState();
}

class _JournalHomePageState extends ConsumerState<JournalHomePage> with WidgetsBindingObserver {
  String _query = '';
  String? _folderId;
  bool _syncing = false;
  JournalSyncReport? _lastSync;
  Future<void> _refresh() async { if (mounted) setState(() {}); }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(ref.read(journalRepositoryProvider).sync().then((report) { if (mounted) setState(() => _lastSync = report); }));
  }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed && !_syncing) { unawaited(ref.read(journalRepositoryProvider).sync().then((report) { if (mounted) setState(() => _lastSync = report); })); } }

  @override
  Widget build(BuildContext context) {
    final repository = ref.watch(journalRepositoryProvider);
    return ConnectlyScaffold(
      title: 'Journal & Documents', selectedIndex: 0,
      onDestinationSelected: (index) { if (index == 0) context.go('/home'); },
      actions: <Widget>[
        IconButton(tooltip: 'Sync documents', onPressed: _syncing ? null : () async { setState(() => _syncing = true); final result = await repository.sync(); if (mounted) setState(() { _syncing = false; _lastSync = result; }); await _refresh(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.message))); }, icon: _syncing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync_rounded)),
        IconButton(tooltip: 'Import file', onPressed: _importFile, icon: const Icon(Icons.file_open_outlined)),
      ],
      floatingActionButton: FloatingActionButton.extended(onPressed: () async { final doc = await repository.createDocument(); if (context.mounted) context.push('/journal/editor/${doc.id}'); }, icon: const Icon(Icons.edit_note_rounded), label: const Text('New document')),
      body: FutureBuilder<List<dynamic>>(
        future: Future.wait<dynamic>(<Future<dynamic>>[repository.documents(folderId: _folderId, query: _query), repository.folders(), repository.storageBytes(), repository.pendingSyncCount()]),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snapshot.data![0] as List<JournalDocument>;
          final folders = snapshot.data![1] as List<JournalFolder>;
          final bytes = snapshot.data![2] as int;
          final pending = snapshot.data![3] as int;
          return LayoutBuilder(builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            return Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              _JournalHero(pending: pending, storageBytes: bytes, syncReport: _lastSync),
              const SizedBox(height: 18),
              TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search your documents...', border: OutlineInputBorder()), onChanged: (value) => setState(() => _query = value)),
              const SizedBox(height: 12),
              SizedBox(height: 42, child: ListView(scrollDirection: Axis.horizontal, children: <Widget>[
                Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: const Text('All documents'), selected: _folderId == null, onSelected: (_) => setState(() => _folderId = null))),
                ...folders.map((folder) => Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(folder.name), selected: _folderId == folder.id, onSelected: (_) => setState(() => _folderId = folder.id)))),
                ActionChip(avatar: const Icon(Icons.create_new_folder_outlined, size: 18), label: const Text('New folder'), onPressed: _createFolder),
              ])),
              const SizedBox(height: 12),
              Expanded(child: docs.isEmpty ? _EmptyJournal(onCreate: () async { final doc = await repository.createDocument(); if (context.mounted) context.push('/journal/editor/${doc.id}'); }, onImport: _importFile) : GridView.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: wide ? 3 : (constraints.maxWidth > 560 ? 2 : 1), mainAxisExtent: 174, crossAxisSpacing: 14, mainAxisSpacing: 14),
                itemCount: docs.length,
                itemBuilder: (context, index) => _DocumentCard(document: docs[index], onTap: () => context.push('/journal/editor/${docs[index].id}'), onPin: () async { await repository.togglePin(docs[index]); setState(() {}); }, onDelete: () async { await repository.deleteDocument(docs[index].id); setState(() {}); }, onMove: () => _moveDocument(docs[index], folders)),
              )),
            ]));
          });
        },
      ),
    );
  }

  Future<void> _moveDocument(JournalDocument doc, List<JournalFolder> folders) async {
    final folderId = await showModalBottomSheet<String?>(context: context, builder: (context) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[const ListTile(title: Text('Move document to folder')), ListTile(leading: const Icon(Icons.inbox_outlined), title: const Text('All documents'), onTap: () => Navigator.pop(context, '')), ...folders.map((folder) => ListTile(leading: const Icon(Icons.folder_outlined), title: Text(folder.name), onTap: () => Navigator.pop(context, folder.id)))])));
    if (folderId != null) { await ref.read(journalRepositoryProvider).moveDocument(doc, folderId.isEmpty ? null : folderId); setState(() {}); }
  }

  Future<void> _createFolder() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(context: context, builder: (context) => AlertDialog(title: const Text('Create folder'), content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(hintText: 'Folder name')), actions: <Widget>[TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Create'))]));
    if (name != null && name.isNotEmpty) { await ref.read(journalRepositoryProvider).createFolder(name); setState(() {}); }
    controller.dispose();
  }

  Future<void> _importFile() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: <String>['pdf', 'docx', 'txt', 'png', 'jpg', 'jpeg'], withData: false);
    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);
    final ext = p.extension(file.path).toLowerCase();
    final repository = ref.read(journalRepositoryProvider);
    if (ext == '.pdf') {
      final doc = await repository.createDocument(title: p.basenameWithoutExtension(file.path));
      final attachment = await repository.addAttachment(doc.id, file, mimeType: 'application/pdf');
      await repository.saveDocument(JournalDocument(id: doc.id, title: doc.title, content: <dynamic>[<String, dynamic>{'insert': 'Imported PDF: ${p.basename(file.path)}\nOpen the Attachments menu to manage or share this file.\n'}], createdAt: doc.createdAt, updatedAt: doc.updatedAt));
      final clearFile = await repository.openAttachment(attachment);
      if (mounted) context.push('/journal/pdf', extra: clearFile.path);
      return;
    }
    if (ext == '.png' || ext == '.jpg' || ext == '.jpeg') {
      final doc = await repository.createDocument(title: p.basenameWithoutExtension(file.path));
      final attachment = await repository.addAttachment(doc.id, file);
      final clearFile = await repository.openAttachment(attachment);
      await repository.saveDocument(JournalDocument(id: doc.id, title: doc.title, content: <dynamic>[<String, dynamic>{'insert': <String, dynamic>{'image': clearFile.path}}, <String, dynamic>{'insert': '\n'}], createdAt: doc.createdAt, updatedAt: doc.updatedAt));
      if (mounted) context.push('/journal/editor/${doc.id}');
      return;
    }
    String text;
    if (ext == '.docx') { text = await repository.importDocx(file); }
    else { text = await file.readAsString(); }
    final doc = await repository.createDocument(title: p.basenameWithoutExtension(file.path));
    final saved = JournalDocument(id: doc.id, title: doc.title, content: <dynamic>[<String, dynamic>{'insert': '$text\n'}], createdAt: doc.createdAt, updatedAt: doc.updatedAt);
    await repository.saveDocument(saved);
    if (mounted) context.push('/journal/editor/${doc.id}');
  }
}

class _JournalHero extends StatelessWidget {
  const _JournalHero({required this.pending, required this.storageBytes, this.syncReport});
  final int pending;
  final int storageBytes;
  final JournalSyncReport? syncReport;
  @override
  Widget build(BuildContext context) {
    final mb = storageBytes / (1024 * 1024);
    final syncText = syncReport?.message ?? (pending == 0 ? 'Offline-ready • All changes synced' : 'Offline-ready • $pending changes waiting to sync');
    return Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: LinearGradient(colors: <Color>[Theme.of(context).colorScheme.primaryContainer, Theme.of(context).colorScheme.surfaceContainerHighest])), child: Row(children: <Widget>[
      Container(width: 54, height: 54, decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface.withValues(alpha: .75), borderRadius: BorderRadius.circular(17)), child: Icon(Icons.auto_stories_rounded, color: Theme.of(context).colorScheme.primary, size: 29)),
      const SizedBox(width: 15), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text('Your ideas, always within reach', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(height: 4), Text(syncText, style: Theme.of(context).textTheme.bodySmall)])),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[Text('${mb.toStringAsFixed(1)} MB', style: Theme.of(context).textTheme.titleSmall), Text('Attachments', style: Theme.of(context).textTheme.labelSmall)]),
    ]));
  }
}

class _DocumentCard extends StatelessWidget {
  const _DocumentCard({required this.document, required this.onTap, required this.onPin, required this.onDelete, required this.onMove});
  final JournalDocument document;
  final VoidCallback onTap;
  final VoidCallback onPin;
  final VoidCallback onDelete;
  final VoidCallback onMove;
  @override
  Widget build(BuildContext context) {
    final excerpt = document.plainText.replaceAll('\n', ' ').trim();
    return Card(child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(18), child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Row(children: <Widget>[Icon(Icons.description_outlined, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 8), Expanded(child: Text(document.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))), if (document.isPinned) const Icon(Icons.push_pin_rounded, size: 17), PopupMenuButton<String>(onSelected: (value) { if (value == 'pin') onPin(); if (value == 'move') onMove(); if (value == 'delete') onDelete(); }, itemBuilder: (_) => <PopupMenuEntry<String>>[PopupMenuItem(value: 'pin', child: Text(document.isPinned ? 'Unpin' : 'Pin')), const PopupMenuItem(value: 'move', child: Text('Move to folder')), const PopupMenuItem(value: 'delete', child: Text('Move to trash'))])]),
      const SizedBox(height: 10), Expanded(child: Text(excerpt.isEmpty ? 'Start writing your thoughts...' : excerpt, maxLines: 3, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))),
      if (document.isConflictCopy) Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: <Widget>[Icon(Icons.compare_arrows_rounded, size: 15, color: Theme.of(context).colorScheme.tertiary), const SizedBox(width: 5), Text('Conflict copy • Review both versions', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.tertiary))])),
      Row(children: <Widget>[Text(_relativeDate(document.updatedAt), style: Theme.of(context).textTheme.labelSmall), const Spacer(), Icon(document.syncStatus == 'synced' ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant), const SizedBox(width: 5), Text(document.syncStatus == 'synced' ? 'Synced' : 'On device', style: Theme.of(context).textTheme.labelSmall)]),
    ]))));
  }
  String _relativeDate(DateTime date) { final difference = DateTime.now().difference(date); if (difference.inMinutes < 1) return 'Just now'; if (difference.inHours < 1) return '${difference.inMinutes}m ago'; if (difference.inDays < 1) return '${difference.inHours}h ago'; return '${date.day}/${date.month}/${date.year}'; }
}

class _EmptyJournal extends StatelessWidget {
  const _EmptyJournal({required this.onCreate, required this.onImport});
  final VoidCallback onCreate;
  final VoidCallback onImport;
  @override
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[Icon(Icons.menu_book_rounded, size: 58, color: Theme.of(context).colorScheme.primary), const SizedBox(height: 14), Text('A fresh page awaits', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 6), const Text('Create your first journal entry or bring in an existing file.'), const SizedBox(height: 18), Wrap(spacing: 10, children: <Widget>[FilledButton.icon(onPressed: onCreate, icon: const Icon(Icons.add), label: const Text('Create document')), OutlinedButton.icon(onPressed: onImport, icon: const Icon(Icons.upload_file), label: const Text('Import file'))]) ]));
}

class JournalEditorPage extends ConsumerStatefulWidget {
  const JournalEditorPage({super.key, required this.documentId});
  final String documentId;
  @override
  ConsumerState<JournalEditorPage> createState() => _JournalEditorPageState();
}

class _JournalEditorPageState extends ConsumerState<JournalEditorPage> {
  final TextEditingController _title = TextEditingController();
  QuillController? _quill;
  JournalDocument? _document;
  Timer? _autosave;
  bool _loading = true;
  bool _saving = false;
  String _saveLabel = 'Saved on this device';
  final JournalExportService _exporter = JournalExportService();

  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final repository = ref.read(journalRepositoryProvider);
    final doc = await repository.document(widget.documentId);
    if (!mounted || doc == null) return;
    _document = doc;
    _title.text = doc.title;
    final editorContent = await repository.prepareEditorContent(doc.content);
    try { _quill = QuillController(document: Document.fromJson(editorContent), selection: const TextSelection.collapsed(offset: 0)); }
    catch (_) { _quill = QuillController.basic(); }
    _quill!.addListener(_scheduleSave);
    setState(() => _loading = false);
  }

  void _scheduleSave() {
    _autosave?.cancel();
    setState(() => _saveLabel = 'Unsaved changes');
    _autosave = Timer(const Duration(milliseconds: 850), _save);
  }

  Future<void> _save() async {
    if (_document == null || _quill == null || _saving) return;
    setState(() { _saving = true; _saveLabel = 'Saving…'; });
    final doc = _document!;
    await ref.read(journalRepositoryProvider).saveDocument(JournalDocument(id: doc.id, title: _title.text, content: await ref.read(journalRepositoryProvider).normalizeEditorContent(_quill!.document.toDelta().toJson()), createdAt: doc.createdAt, updatedAt: doc.updatedAt, folderId: doc.folderId, isPinned: doc.isPinned, revision: doc.revision, serverUpdatedAt: doc.serverUpdatedAt, conflictOfId: doc.conflictOfId), createVersion: true);
    _document = await ref.read(journalRepositoryProvider).document(doc.id);
    unawaited(ref.read(journalRepositoryProvider).sync().then<void>((_) {}));
    if (mounted) setState(() { _saving = false; _saveLabel = 'Saved on this device'; });
  }

  @override
  void dispose() { _autosave?.cancel(); _quill?.removeListener(_scheduleSave); _quill?.dispose(); _title.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (_loading || _quill == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      appBar: AppBar(leading: const BackButton(), title: TextField(controller: _title, onChanged: (_) => _scheduleSave(), decoration: const InputDecoration(border: InputBorder.none, hintText: 'Document title'), style: Theme.of(context).textTheme.titleLarge), actions: <Widget>[
        if (wide) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text(_saveLabel, style: Theme.of(context).textTheme.labelSmall))),
        IconButton(tooltip: 'Document history', onPressed: _showHistory, icon: const Icon(Icons.history_rounded)),
        PopupMenuButton<String>(onSelected: _handleAction, itemBuilder: (_) => const <PopupMenuEntry<String>>[PopupMenuItem(value: 'pdf', child: Text('Export PDF')), PopupMenuItem(value: 'docx', child: Text('Export DOCX')), PopupMenuItem(value: 'txt', child: Text('Export TXT')), PopupMenuItem(value: 'print', child: Text('Print')), PopupMenuItem(value: 'share', child: Text('Share as PDF')), PopupMenuItem(value: 'attachment', child: Text('Add attachment')), PopupMenuItem(value: 'image', child: Text('Insert image')), PopupMenuItem(value: 'attachments', child: Text('Manage attachments')), PopupMenuItem(value: 'table', child: Text('Insert table')), PopupMenuItem(value: 'history', child: Text('Version history'))]),
        IconButton(tooltip: 'Save', onPressed: _save, icon: const Icon(Icons.save_outlined)),
      ],
      ),
      body: Column(children: <Widget>[
        if (_document?.isConflictCopy == true) Container(width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), color: Theme.of(context).colorScheme.tertiaryContainer, child: Row(children: <Widget>[const Icon(Icons.compare_arrows_rounded, size: 19), const SizedBox(width: 8), const Expanded(child: Text('This is a preserved cloud version from a sync conflict. Your other version is still available.')), if (_document?.conflictOfId != null) TextButton(onPressed: _reviewConflict, child: const Text('Review versions'))])),
        Container(color: Theme.of(context).colorScheme.surfaceContainerLow, child: QuillSimpleToolbar(controller: _quill!, config: const QuillSimpleToolbarConfig())),
        Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 960), child: Padding(padding: const EdgeInsets.fromLTRB(18, 20, 18, 12), child: QuillEditor.basic(controller: _quill!, config: QuillEditorConfig(padding: const EdgeInsets.all(20), embedBuilders: <EmbedBuilder>[...FlutterQuillEmbeds.editorBuilders(), JournalTableEmbedBuilder(onEdit: _editTableAt)])))))),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(children: <Widget>[Icon(Icons.offline_pin_outlined, size: 16, color: Theme.of(context).colorScheme.primary), const SizedBox(width: 6), Expanded(child: Text(_saveLabel, style: Theme.of(context).textTheme.labelSmall)), Text('${_quill!.document.toPlainText().trim().length} characters', style: Theme.of(context).textTheme.labelSmall)]))),
      ]),
    );
  }

  Future<void> _handleAction(String action) async {
    await _save();
    final title = _title.text.trim().isEmpty ? 'Untitled' : _title.text.trim();
    final text = _quill!.document.toPlainText();
    final repository = ref.read(journalRepositoryProvider);
    if (action == 'pdf' || action == 'share' || action == 'print') {
      final resolvedDelta = await repository.prepareEditorContent(_quill!.document.toDelta().toJson());
      final file = await _exporter.createPdf(title: title, delta: resolvedDelta, accountId: repository.localAccountScope);
      if (action == 'print') { await _exporter.printPdf(file); }
      else if (action == 'share') { await Share.shareXFiles(<XFile>[XFile(file.path)], text: title); }
      else if (mounted) context.push('/journal/pdf', extra: file.path);
    } else if (action == 'docx') {
      final file = await repository.exportDocx(title, text, accountId: repository.localAccountScope);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('DOCX ready: ${p.basename(file.path)}')));
      await Share.shareXFiles(<XFile>[XFile(file.path)], text: title);
    } else if (action == 'txt') {
      final dir = await Directory(p.join((await getTemporaryDirectory()).path, 'Connectly', repository.localAccountScope)).create(recursive: true);
      final safeTitle = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File(p.join(dir.path, '$safeTitle.txt'));
      await file.writeAsString(text, flush: true);
      await Share.shareXFiles(<XFile>[XFile(file.path)], text: title);
    } else if (action == 'attachment') { await _addAttachment(); }
    else if (action == 'image') { await _insertImage(); }
    else if (action == 'attachments') { await _showAttachments(); }
    else if (action == 'table') { await _insertTable(); }
    else if (action == 'history') { await _showHistory(); }
  }

  Future<void> _addAttachment() async {
    final picked = await FilePicker.platform.pickFiles(withData: false);
    if (picked == null || picked.files.single.path == null) return;
    await ref.read(journalRepositoryProvider).addAttachment(widget.documentId, File(picked.files.single.path!));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Attachment copied into your offline document storage.')));
  }

  Future<void> _showAttachments() async {
    final repository = ref.read(journalRepositoryProvider);
    final items = await repository.attachments(widget.documentId);
    if (!mounted) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (sheetContext) => SafeArea(child: SizedBox(height: MediaQuery.sizeOf(sheetContext).height * .6, child: Column(children: <Widget>[Padding(padding: const EdgeInsets.all(18), child: Text('Document attachments', style: Theme.of(sheetContext).textTheme.titleLarge)), Expanded(child: items.isEmpty ? const Center(child: Text('No attachments yet.')) : ListView.builder(itemCount: items.length, itemBuilder: (context, index) { final item = items[index]; return ListTile(leading: Icon(item.mimeType == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.attach_file), title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text('${(item.sizeBytes / 1024).toStringAsFixed(1)} KB • ${item.syncStatus}'), onTap: () async { Navigator.pop(sheetContext); final clearFile = await repository.openAttachment(item); if (item.mimeType == 'application/pdf') { this.context.push('/journal/pdf', extra: clearFile.path); } else { await Share.shareXFiles(<XFile>[XFile(clearFile.path)]); } }, trailing: IconButton(tooltip: 'Remove attachment', icon: const Icon(Icons.delete_outline), onPressed: () async { await repository.removeAttachment(item); if (sheetContext.mounted) Navigator.pop(sheetContext); if (mounted) _showAttachments(); })); }))]))));
  }

  Future<void> _insertImage() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: false);
    if (picked == null || picked.files.single.path == null) return;
    final attachment = await ref.read(journalRepositoryProvider).addAttachment(widget.documentId, File(picked.files.single.path!));
    final clearFile = await ref.read(journalRepositoryProvider).openAttachment(attachment);
    final selection = _quill!.selection;
    _quill!.replaceText(selection.start, selection.end - selection.start, BlockEmbed.image(clearFile.path), TextSelection.collapsed(offset: selection.start + 1));
    _scheduleSave();
  }

  Future<void> _insertTable() async {
    final rows = List<List<String>>.generate(3, (r) => List<String>.generate(3, (c) => r == 0 ? 'Column ${c + 1}' : ''));
    final result = await _showTableEditor(rows);
    if (result == null || !mounted) return;
    final selection = _quill!.selection;
    final offset = selection.start;
    _quill!.replaceText(
      offset,
      selection.end - selection.start,
      BlockEmbed.custom(JournalTableEmbed.fromRows(result)),
      TextSelection.collapsed(offset: offset + 1),
    );
    _scheduleSave();
  }

  Future<void> _editTableAt(BuildContext context, int offset, List<List<String>> rows) async {
    final result = await _showTableEditor(rows);
    if (result == null || !mounted) return;
    _quill!.replaceText(offset, 1, BlockEmbed.custom(JournalTableEmbed.fromRows(result)), TextSelection.collapsed(offset: offset + 1));
    _scheduleSave();
  }

  Future<List<List<String>>?> _showTableEditor(List<List<String>> initial) =>
      showDialog<List<List<String>>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _JournalTableEditorDialog(initial: initial),
      );

  Future<void> _reloadRestoredDocument() async {
    final restored = await ref.read(journalRepositoryProvider).document(widget.documentId);
    if (!mounted || restored == null) return;
    _quill?.removeListener(_scheduleSave);
    _quill?.dispose();
    _document = restored;
    _title.text = restored.title;
    final editorContent = await ref.read(journalRepositoryProvider).prepareEditorContent(restored.content);
    _quill = QuillController(document: Document.fromJson(editorContent), selection: const TextSelection.collapsed(offset: 0));
    _quill!.addListener(_scheduleSave);
    setState(() => _saveLabel = 'Restored version saved on this device');
    unawaited(ref.read(journalRepositoryProvider).sync().then<void>((_) {}));
  }

  Future<void> _reviewConflict() async {
    final current = _document;
    final sourceId = current?.conflictOfId;
    if (current == null || sourceId == null) return;
    final original = await ref.read(journalRepositoryProvider).document(sourceId);
    if (!mounted) return;
    if (original == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The original document is no longer available on this device.')));
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(child: Padding(
        padding: const EdgeInsets.all(18),
        child: SizedBox(height: MediaQuery.sizeOf(sheetContext).height * .78, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
          Text('Resolve sync conflict', style: Theme.of(sheetContext).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text('Both copies are preserved. Compare the cloud snapshot with your device version, then choose what to do.'),
          const SizedBox(height: 14),
          Expanded(child: ListView(children: <Widget>[
            _ConflictPreviewCard(label: 'CLOUD VERSION', title: current.title, body: current.plainText),
            const SizedBox(height: 12),
            _ConflictPreviewCard(label: 'YOUR DEVICE VERSION', title: original.title, body: original.plainText),
          ])),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () => Navigator.pop(sheetContext, 'keep'), icon: const Icon(Icons.copy_all_outlined), label: const Text('Keep both versions')),
          FilledButton.icon(onPressed: () => Navigator.pop(sheetContext, 'useCloud'), icon: const Icon(Icons.cloud_download_outlined), label: const Text('Use cloud version for original')),
          TextButton(onPressed: () => Navigator.pop(sheetContext, 'openOriginal'), child: const Text('Open device version')),
        ])),
      )),
    );
    if (!mounted) return;
    if (choice == 'openOriginal') {
      context.push('/journal/editor/$sourceId');
    } else if (choice == 'useCloud') {
      final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Replace the device version?'),
        content: const Text('The cloud copy will replace the current original document. The current device version will first be saved in document history. The cloud conflict copy will remain available.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Replace original')),
        ],
      ));
      if (confirmed == true && mounted) {
        await ref.read(journalRepositoryProvider).saveDocument(JournalDocument(
          id: original.id,
          title: current.title.replaceAll(' (cloud conflict copy)', ''),
          content: current.content,
          createdAt: original.createdAt,
          updatedAt: original.updatedAt,
          folderId: original.folderId,
          isPinned: original.isPinned,
          revision: original.revision,
          serverUpdatedAt: original.serverUpdatedAt,
        ), createVersion: true);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cloud version applied. Your previous device version is saved in history.')));
          context.go('/journal/editor/$sourceId');
        }
      }
    }
  }

  Future<void> _showHistory() async {
    await _save();
    final versions = await ref.read(journalRepositoryProvider).versions(widget.documentId);
    if (!mounted) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (sheetContext) => SafeArea(child: SizedBox(height: MediaQuery.sizeOf(sheetContext).height * .65, child: Column(children: <Widget>[Padding(padding: const EdgeInsets.all(18), child: Text('Document history', style: Theme.of(sheetContext).textTheme.titleLarge)), Expanded(child: versions.isEmpty ? const Center(child: Text('Your previous versions will appear here as you edit.')) : ListView.builder(itemCount: versions.length, itemBuilder: (context, index) { final version = versions[index]; final date = DateTime.tryParse(version['created_at'] as String? ?? '')?.toLocal(); return ListTile(leading: const Icon(Icons.history), title: Text(version['title'] as String), subtitle: Text(date?.toString() ?? ''), trailing: TextButton(onPressed: () async { await ref.read(journalRepositoryProvider).restoreVersion(version, _document!); if (sheetContext.mounted) Navigator.pop(sheetContext); await _reloadRestoredDocument(); }, child: const Text('Restore'))); })),]))));
  }
}

class _ConflictPreviewCard extends StatelessWidget {
  const _ConflictPreviewCard({required this.label, required this.title, required this.body});
  final String label;
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text(body.trim().isEmpty ? 'No text content' : body.trim(), maxLines: 10, overflow: TextOverflow.ellipsis),
    ])),
  );
}

class _JournalTableEditorDialog extends StatefulWidget {
  const _JournalTableEditorDialog({required this.initial});
  final List<List<String>> initial;
  @override
  State<_JournalTableEditorDialog> createState() => _JournalTableEditorDialogState();
}

class _JournalTableEditorDialogState extends State<_JournalTableEditorDialog> {
  late List<List<TextEditingController>> _cells;
  int get _columns => _cells.isEmpty ? 1 : _cells.first.length;

  @override
  void initState() {
    super.initState();
    final rows = widget.initial.isEmpty ? <List<String>>[<String>['Column 1', 'Column 2'], <String>['', '']] : widget.initial;
    final columns = rows.map((row) => row.length).reduce((a, b) => a > b ? a : b).clamp(1, 8).toInt();
    _cells = rows.map((row) => List<TextEditingController>.generate(columns, (column) => TextEditingController(text: column < row.length ? row[column] : ''))).toList();
  }

  void _addRow() => setState(() => _cells.add(List<TextEditingController>.generate(_columns, (_) => TextEditingController())));
  void _addColumn() => setState(() { for (final row in _cells) { row.add(TextEditingController()); } });
  void _removeRow() { if (_cells.length <= 1) return; setState(() { for (final cell in _cells.removeLast()) { cell.dispose(); } }); }
  void _removeColumn() { if (_columns <= 1) return; setState(() { for (final row in _cells) { row.removeLast().dispose(); } }); }

  @override
  void dispose() { for (final row in _cells) { for (final cell in row) { cell.dispose(); } } super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit table'),
    content: SizedBox(width: MediaQuery.sizeOf(context).width < 808 ? MediaQuery.sizeOf(context).width - 48 : 760, height: 440, child: Column(children: <Widget>[
      Wrap(spacing: 8, runSpacing: 4, children: <Widget>[
        OutlinedButton.icon(onPressed: _cells.length >= 30 ? null : _addRow, icon: const Icon(Icons.add), label: const Text('Add row')),
        OutlinedButton.icon(onPressed: _columns >= 8 ? null : _addColumn, icon: const Icon(Icons.view_column_outlined), label: const Text('Add column')),
        TextButton.icon(onPressed: _cells.length <= 1 ? null : _removeRow, icon: const Icon(Icons.remove), label: const Text('Remove last row')),
        TextButton.icon(onPressed: _columns <= 1 ? null : _removeColumn, icon: const Icon(Icons.remove), label: const Text('Remove last column')),
      ]),
      const SizedBox(height: 10),
      Expanded(child: SingleChildScrollView(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(
        columns: List<DataColumn>.generate(_columns, (column) => DataColumn(label: Text('Column ${column + 1}'))),
        rows: List<DataRow>.generate(_cells.length, (row) => DataRow(cells: List<DataCell>.generate(_columns, (column) => DataCell(SizedBox(
          width: 150,
          child: TextField(controller: _cells[row][column], minLines: 1, maxLines: 3, decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), hintText: 'Enter cell text')),
        ))))),
      )))),
      const Align(alignment: Alignment.centerLeft, child: Text('Tip: use the first row for column headings.', style: TextStyle(fontSize: 12))),
    ])),
    actions: <Widget>[
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton.icon(onPressed: () => Navigator.pop(context, _cells.map((row) => row.map((cell) => cell.text.trim()).toList()).toList()), icon: const Icon(Icons.check), label: const Text('Save table')),
    ],
  );
}

class JournalPdfPage extends StatelessWidget {
  const JournalPdfPage({super.key, required this.path});
  final String path;
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('PDF document'), actions: <Widget>[IconButton(tooltip: 'Share PDF', onPressed: () => Share.shareXFiles(<XFile>[XFile(path)]), icon: const Icon(Icons.share_outlined)), IconButton(tooltip: 'Print PDF', onPressed: () => JournalExportService().printPdf(File(path)), icon: const Icon(Icons.print_outlined))]), body: PdfViewer.file(path));
}
