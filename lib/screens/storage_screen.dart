import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/firebase.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';

class StorageScreen extends StatelessWidget {
  const StorageScreen({super.key, required this.project});
  final String project;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const SvcTitle(Svc.storage)),
      body: AsyncView<List<String>>(
        load: () => listBuckets(project),
        builder: (context, buckets, _) {
          if (buckets.isEmpty) return const EmptyView('Este proyecto no tiene buckets de Storage.');
          return ListView(children: [
            for (final b in buckets)
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(b),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => FolderScreen(project: project, bucket: b, prefix: '')),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

bool isImage(Map<String, dynamic> o) => '${o['contentType']}'.startsWith('image/');

class FolderScreen extends StatefulWidget {
  const FolderScreen({super.key, required this.project, required this.bucket, required this.prefix});
  final String project;
  final String bucket;
  final String prefix;

  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> {
  final _key = GlobalKey<AsyncViewState<ObjPage>>();
  bool _uploading = false;

  Future<void> _upload() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty || !mounted) return;
    setState(() => _uploading = true);
    var n = 0;
    for (final f in files) {
      final ok = await runAction(context, () async {
        final bytes = await f.readAsBytes();
        await uploadObject(widget.project, widget.bucket, '${widget.prefix}${f.name}', bytes, _mime(f.extension));
      });
      if (ok) n++;
      if (!mounted) return;
    }
    setState(() => _uploading = false);
    toast(context, '$n archivo(s) subido(s)');
    _key.currentState?.reload();
  }

  Future<void> _newFolder() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nueva carpeta'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'nombre')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Crear')),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FolderScreen(project: widget.project, bucket: widget.bucket, prefix: '${widget.prefix}$name/'),
      ),
    );
    toast(context, 'La carpeta aparecerá cuando subas un archivo dentro');
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.prefix.isEmpty
        ? widget.bucket
        : widget.prefix.substring(0, widget.prefix.length - 1).split('/').last;
    return Scaffold(
      appBar: AppBar(
        title: SvcTitle(Svc.storage, title: title, subtitle: '/${widget.prefix}'),
        actions: [
          IconButton(tooltip: 'Nueva carpeta', icon: const Icon(Icons.create_new_folder_outlined), onPressed: _newFolder),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _uploading ? null : _upload,
        icon: _uploading
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.upload),
        label: const Text('Subir'),
      ),
      body: AsyncView<ObjPage>(
        key: _key,
        load: () => listObjects(widget.project, widget.bucket, widget.prefix),
        builder: (context, page, reload) {
          if (page.folders.isEmpty && page.files.isEmpty) return const EmptyView('Carpeta vacía.');
          return ListView(padding: const EdgeInsets.only(bottom: 88), children: [
            for (final f in page.folders)
              ListTile(
                leading: Icon(Icons.folder_rounded, color: Svc.storage.color),
                title: Text(f.substring(widget.prefix.length, f.length - 1)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => FolderScreen(project: widget.project, bucket: widget.bucket, prefix: f),
                  ),
                ),
              ),
            for (final o in page.files)
              ListTile(
                leading: isImage(o)
                    ? const Icon(Icons.image_outlined)
                    : const Icon(Icons.insert_drive_file_outlined),
                title: Text((o['name'] as String).substring(widget.prefix.length)),
                subtitle: Text('${fmtBytes(o['size'])} · ${ago(parseIso(o['updated']))}'),
                onTap: () async {
                  final deleted = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FileDetail(project: widget.project, bucket: widget.bucket, obj: o),
                    ),
                  );
                  if (deleted == true) reload();
                },
              ),
            if (page.next != null)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Hay más de 200 archivos; se muestran los primeros.', textAlign: TextAlign.center),
              ),
          ]);
        },
      ),
    );
  }
}

class FileDetail extends StatelessWidget {
  const FileDetail({super.key, required this.project, required this.bucket, required this.obj});
  final String project;
  final String bucket;
  final Map<String, dynamic> obj;

  String get name => obj['name'] as String;

  String? get downloadUrl {
    final tokens = obj['metadata']?['firebaseStorageDownloadTokens'] as String?;
    if (tokens == null) return null;
    return 'https://firebasestorage.googleapis.com/v0/b/$bucket/o/${Uri.encodeComponent(name)}'
        '?alt=media&token=${tokens.split(',').first}';
  }

  @override
  Widget build(BuildContext context) {
    final meta = (obj['metadata'] as Map?)?.cast<String, dynamic>() ?? {};
    Widget row(String k, dynamic v) => v == null
        ? const SizedBox.shrink()
        : ListTile(dense: true, title: Text(k), subtitle: SelectableText('$v'), onLongPress: () => copy(context, '$v'));
    final isText = '${obj['contentType']}'.startsWith('text/') || '${obj['contentType']}'.contains('json');
    return Scaffold(
      appBar: AppBar(
        title: SvcTitle(Svc.storage, title: name.split('/').last),
        actions: [
          IconButton(
            tooltip: 'Borrar',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (!await confirm(context, 'Borrar archivo', 'Se borrará "$name". No se puede deshacer.',
                  ok: 'Borrar')) {
                return;
              }
              if (!context.mounted) return;
              final ok = await runAction(context, () => deleteObject(project, bucket, name), done: 'Archivo borrado');
              if (ok && context.mounted) Navigator.pop(context, true);
            },
          ),
        ],
      ),
      body: ListView(children: [
        if (isImage(obj) && (int.tryParse('${obj['size']}') ?? 0) < 15 * 1024 * 1024)
          FutureBuilder(
            future: downloadObject(project, bucket, name),
            builder: (context, snap) {
              if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(friendlyError(snap.error!)));
              if (!snap.hasData) {
                return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
              }
              return InteractiveViewer(child: Image.memory(snap.data!, fit: BoxFit.contain));
            },
          ),
        if (isText && (int.tryParse('${obj['size']}') ?? 0) < 512 * 1024)
          FutureBuilder(
            future: downloadObject(project, bucket, name),
            builder: (context, snap) => Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: snap.hasData
                    ? SelectableText(utf8.decode(snap.data!, allowMalformed: true),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12), maxLines: 60)
                    : const LinearProgressIndicator(),
              ),
            ),
          ),
        row('Ruta', name),
        row('Tipo', obj['contentType']),
        row('Tamaño', fmtBytes(obj['size'])),
        row('Creado', fmtDate(parseIso(obj['timeCreated']))),
        row('Actualizado', fmtDate(parseIso(obj['updated']))),
        row('MD5', obj['md5Hash']),
        row('Cache-Control', obj['cacheControl']),
        for (final e in meta.entries)
          if (e.key != 'firebaseStorageDownloadTokens') row('meta: ${e.key}', e.value),
        if (downloadUrl != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton.icon(
              onPressed: () => copy(context, downloadUrl!),
              icon: const Icon(Icons.link),
              label: const Text('Copiar enlace público de descarga'),
            ),
          ),
      ]),
    );
  }
}

String _mime(String? ext) => switch ((ext ?? '').toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'svg' => 'image/svg+xml',
      'pdf' => 'application/pdf',
      'json' => 'application/json',
      'txt' => 'text/plain',
      'html' => 'text/html',
      'css' => 'text/css',
      'js' => 'application/javascript',
      'mp4' => 'video/mp4',
      'mp3' => 'audio/mpeg',
      'zip' => 'application/zip',
      'csv' => 'text/csv',
      _ => 'application/octet-stream',
    };
