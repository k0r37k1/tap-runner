import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';

import 'driver.dart';
import 'flow.dart';
import 'main.dart';

String flowName(File file) => file.uri.pathSegments.last.replaceFirst(RegExp(r'\.ya?ml$'), '');

/// Flows are plain files in the app's documents folder, visible in the Files app.
class FlowsPage extends StatefulWidget {
  const FlowsPage(this.driver, {required this.documents, super.key});
  final Driver driver;
  final String documents;

  @override
  State<FlowsPage> createState() => _FlowsPageState();
}

class _FlowsPageState extends State<FlowsPage> with WidgetsBindingObserver {
  List<File>? _files;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final dir = await Directory(widget.documents).create(recursive: true);
    final files = [
      await for (final f in dir.list())
        if (f is File && RegExp(r'\.ya?ml$').hasMatch(f.path)) f,
    ]..sort((a, b) => flowName(a).toLowerCase().compareTo(flowName(b).toLowerCase()));
    if (mounted) setState(() => _files = files);
  }

  Future<void> _open(File? file) async {
    try {
      final text = await file?.readAsString();
      if (!mounted) return;
      await Navigator.push(
        context,
        CupertinoPageRoute<void>(
          builder: (_) => FlowEditor(widget.driver, documents: widget.documents, file: file, text: text ?? _template),
        ),
      );
    } on FileSystemException catch (e) {
      if (mounted) await showError(context, 'Datei nicht lesbar: ${e.message}');
    }
    await _load();
  }

  static const _template = 'appId: com.apple.Preferences\n---\n- launchApp\n- tapOn: Allgemein\n';

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: CupertinoColors.systemGroupedBackground,
    child: CustomScrollView(
      slivers: [
        CupertinoSliverNavigationBar(
          largeTitle: const Text('Tap Runner'),
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => _open(null),
            child: const Icon(CupertinoIcons.add, semanticLabel: 'Neuer Flow'),
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              'Verbunden: Eine KI am Mac kann dieses iPhone jetzt steuern. '
              'Halte das App-Symbol gedrückt und tippe auf Stop, um die Verbindung zu beenden.',
            ),
          ),
        ),
        SliverSafeArea(
          top: false,
          sliver: SliverToBoxAdapter(
            child: switch (_files) {
              null => const SizedBox.shrink(),
              [] => const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Noch keine Flows. Lege mit + einen an oder kopiere YAML-Dateien aus Maestro Studio '
                  'in der Dateien-App in den Ordner Tap Runner.',
                ),
              ),
              final files => CupertinoListSection.insetGrouped(
                children: [
                  for (final f in files)
                    CupertinoListTile.notched(
                      title: Text(flowName(f)),
                      trailing: const CupertinoListTileChevron(),
                      onTap: () => _open(f),
                    ),
                ],
              ),
            },
          ),
        ),
      ],
    ),
  );
}

class FlowEditor extends StatefulWidget {
  const FlowEditor(this.driver, {required this.documents, required this.file, required this.text, super.key});
  final Driver driver;
  final String documents;
  final File? file;
  final String text;

  @override
  State<FlowEditor> createState() => _FlowEditorState();
}

class _FlowEditorState extends State<FlowEditor> with WidgetsBindingObserver {
  late File? _file = widget.file;
  late final _name = TextEditingController(text: _file == null ? '' : flowName(_file!));
  late final _text = TextEditingController(text: widget.text);
  late var _saved = (_name.text, _text.text);
  File? _draft;

  bool get _unsaved => (_name.text, _text.text) != _saved;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Stop on the app icon ends the app at once, so unsaved text goes into a draft of its own before that.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden || !_unsaved) return;
    try {
      (_draft ??= _newDraft()).writeAsStringSync(_text.text, flush: true);
    } on FileSystemException catch (e) {
      debugPrint('Entwurf nicht gesichert: ${e.message}');
    }
  }

  File _newDraft() {
    for (var i = 1; ; i++) {
      final file = File('${widget.documents}/Entwurf${i == 1 ? '' : ' $i'}.yaml');
      if (!file.existsSync()) return file;
    }
  }

  void _dropDraft() {
    final draft = _draft;
    _draft = null;
    if (draft != null && draft.existsSync()) draft.deleteSync();
  }

  Future<void> _confirmDiscard() async {
    final discard = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Änderungen verwerfen?'),
        content: const Text('Der Flow ist noch nicht gesichert.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(context, false), child: const Text('Weiter bearbeiten')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Verwerfen'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    _dropDraft();
    Navigator.pop(context);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _name.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<bool> _save() async {
    try {
      final name = _name.text.trim();
      if (name.isEmpty || name.startsWith('.') || name.contains('/')) {
        throw const FormatException('Gib dem Flow einen Namen ohne Schrägstrich.');
      }
      final old = _file;
      if (old == null || flowName(old) != name) {
        final target = File('${widget.documents}/$name.yaml');
        if (target.existsSync() || File('${widget.documents}/$name.yml').existsSync()) {
          throw FormatException('Es gibt schon einen Flow mit dem Namen $name.');
        }
        await target.writeAsString(_text.text, flush: true);
        if (old != null) await old.delete();
        _file = target;
      } else {
        await old.writeAsString(_text.text, flush: true);
      }
      _dropDraft();
      if (mounted) setState(() => _saved = (_name.text, _text.text));
      return true;
    } on FormatException catch (e) {
      if (mounted) await showError(context, e);
    } on FileSystemException catch (e) {
      if (mounted) await showError(context, 'Nicht gespeichert: ${e.message}');
    }
    return false;
  }

  Future<void> _run() async {
    FocusScope.of(context).unfocus();
    if (!await _save()) return;
    try {
      final flow = parseFlow(_text.text, folder: widget.documents);
      await widget.driver.startFlow(_name.text.trim(), flow);
    } on Exception catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _delete() async {
    final sure = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Flow löschen?'),
        content: const Text('Die Datei wird endgültig entfernt.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await _file?.delete();
      _dropDraft();
      if (mounted) Navigator.pop(context);
    } on FileSystemException catch (e) {
      if (mounted) await showError(context, 'Nicht gelöscht: ${e.message}');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_name, _text]),
    builder: (context, page) => PopScope(
      canPop: !_unsaved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: page!,
    ),
    child: CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Flow'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () async {
            if (await _save() && context.mounted) Navigator.pop(context);
          },
          child: const Text('Sichern'),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CupertinoTextField(controller: _name, placeholder: 'Name', padding: const EdgeInsets.all(12)),
              const SizedBox(height: 12),
              Expanded(
                child: CupertinoTextField(
                  controller: _text,
                  expands: true,
                  maxLines: null,
                  autocorrect: false,
                  enableSuggestions: false,
                  smartQuotesType: SmartQuotesType.disabled,
                  smartDashesType: SmartDashesType.disabled,
                  textCapitalization: TextCapitalization.none,
                  textAlignVertical: TextAlignVertical.top,
                  padding: const EdgeInsets.all(12),
                  style: const TextStyle(fontFamily: 'Menlo', fontSize: 14),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (_file != null)
                    CupertinoButton(
                      onPressed: _delete,
                      child: const Icon(
                        CupertinoIcons.trash,
                        color: CupertinoColors.destructiveRed,
                        semanticLabel: 'Flow löschen',
                      ),
                    ),
                  Expanded(
                    child: CupertinoButton.filled(onPressed: _run, child: const Text('Ausführen')),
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
