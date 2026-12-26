import 'dart:io';

import 'package:yaml/yaml.dart';

/// Commands the driver's FlowRunner understands.
const supportedCommands = {
  'launchApp', 'stopApp', 'killApp', 'openLink', 'tapOn', 'doubleTapOn', 'longPressOn', 'swipe', 'scroll', //
  'scrollUntilVisible', 'back', 'inputText', 'inputRandomText', 'inputRandomNumber', 'inputRandomEmail',
  'inputRandomPersonName', 'inputRandomCityName', 'inputRandomCountryName', 'inputRandomColorName', 'eraseText',
  'copyTextFrom', 'setClipboard', 'pasteText', 'pressKey', 'hideKeyboard', 'assertVisible', 'assertNotVisible',
  'assertTrue', 'extendedWaitUntil', 'waitForAnimationToEnd', 'takeScreenshot', 'assertScreenshot', 'setLocation',
  'travel', 'setOrientation', 'setDarkMode', 'toggleDarkMode', 'assertDarkMode', 'assertLightMode', 'addMedia',
  'repeat', 'retry', 'runFlow', 'runScript', 'evalScript',
};

const _ownData = 'iOS lässt niemanden Daten oder Rechte anderer Apps ändern.';
const _ai = 'Das bräuchte einen API-Key. Lass stattdessen eine KI am Mac mit tool/tap prüfen.';
const _airplane = 'Dafür gibt es keine Schnittstelle. Öffne im Flow die Einstellungen und tippe den Schalter an.';
const _recording = 'Starte die Bildschirmaufnahme im Kontrollzentrum.';
const impossibleCommands = {
  'clearState': _ownData, 'clearKeychain': _ownData, 'setPermissions': _ownData, //
  'assertWithAI': _ai, 'assertNoDefectsWithAI': _ai, 'extractTextWithAI': _ai,
  'setAirplaneMode': _airplane, 'toggleAirplaneMode': _airplane,
  'startRecording': _recording, 'stopRecording': _recording,
};

/// Parses a Maestro flow file into what the driver runs: appId, env, onFlowStart, commands, onFlowComplete.
/// Files named in the flow are looked up in [folder] and included, but only from inside [root], which is [folder] of the
/// outermost flow. Throws a readable [FormatException].
Map<String, Object?> parseFlow(String source, {String folder = '.', String? root, Set<String> parents = const {}}) {
  final top = Directory(root ?? folder).absolute.uri.normalizePath().toFilePath();
  final List<YamlDocument> docs;
  try {
    docs = loadYamlDocuments(source);
  } on YamlException catch (e) {
    throw FormatException('YAML-Fehler: ${e.message} (Zeile ${(e.span?.start.line ?? 0) + 1})');
  }
  final values = docs.map((d) => _plain(d.contents.value)).toList();
  if (values.isEmpty || values.last is! List) throw const FormatException('Der Flow enthält keine Schritte.');
  final header = values.length > 1 && values.first is Map ? values.first as Map<String, Object?> : const {};

  String inside(String name) {
    final path = File('$folder/$name').absolute.uri.normalizePath().toFilePath();
    if (!path.startsWith(top.endsWith('/') ? top : '$top/')) {
      throw FormatException('Pfad liegt außerhalb des Flow-Ordners: $name');
    }
    return path;
  }

  String read(String name) {
    try {
      return File(inside(name)).readAsStringSync();
    } on FileSystemException {
      throw FormatException('Datei nicht gefunden: $name');
    }
  }

  late final List<Object?> Function(Object?) steps;

  Map<String, Object?> include(String name, Map<String, Object?> args) {
    final path = inside(name);
    if (parents.contains(path)) throw FormatException('$name ruft sich selbst auf.');
    final flow = parseFlow(read(name), folder: File(path).parent.path, root: top, parents: {...parents, path});
    return {
      ...args,
      ...flow,
      'env': {...?flow['env'] as Map?, ...?args['env'] as Map?},
    };
  }

  Object? step(Object? value) {
    final (Object? name, Object? args) = switch (value) {
      Map(length: 1) => (value.keys.first, value.values.first),
      _ => (value, null),
    };
    if (impossibleCommands[name] case final reason?) throw FormatException('$name geht auf dem iPhone nicht. $reason');
    if (!supportedCommands.contains(name)) throw FormatException('Unbekannter Befehl: $name');
    final map = args is Map<String, Object?> ? args : <String, Object?>{};
    final file = args is String ? args : map['file'];
    switch (name) {
      case 'runScript':
        if (file is! String) throw const FormatException('runScript braucht file.');
        return {
          name: {...map, 'file': file, 'source': read(file)},
        };
      case 'runFlow' || 'retry' when file is String:
        return {name: include(file, map)};
      case 'runFlow' || 'retry' || 'repeat':
        if (map['commands'] == null) throw FormatException('$name braucht commands.');
        return {
          name: {...map, 'commands': steps(map['commands'])},
        };
      case 'addMedia':
        final files = args is List ? args : map['files'];
        if (files is! List) throw const FormatException('addMedia braucht files.');
        return {
          name: {
            ...map,
            'files': [for (final f in files) inside('$f')],
          },
        };
      // The driver evaluates every ${...}; plain scripts are allowed too.
      case 'evalScript':
        final script = '${args is String ? args : map['script']}';
        return {
          name: {...map, 'script': script.contains(r'${') ? script : '\${$script}'},
        };
    }
    return value;
  }

  steps = (list) =>
      list is List ? list.map(step).toList() : throw const FormatException('Schritte müssen eine Liste sein.');

  return {
    'appId': ?header['appId'],
    'env': ?header['env'],
    for (final hook in ['onFlowStart', 'onFlowComplete'])
      if (header[hook] != null) hook: steps(header[hook]),
    'commands': steps(values.last),
  };
}

Object? _plain(Object? v) => switch (v) {
  Map() => <String, Object?>{for (final e in v.entries) '${e.key}': _plain(e.value)},
  List() => [for (final e in v) _plain(e)],
  _ => v,
};
