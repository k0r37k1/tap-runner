import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tap_runner/flow.dart';

void main() {
  test('parses header, hooks and nested commands, leaves variables to the driver', () {
    final flow = parseFlow(r'''
appId: com.apple.Preferences
env: {ZIEL: Allgemein}
onFlowStart: [launchApp]
onFlowComplete: [{pressKey: home}]
---
- tapOn: ${ZIEL}
- evalScript: output.x = 1
- repeat:
    while: {true: '${output.x < 3}'}
    commands: [scroll]
''');
    expect(flow, {
      'appId': 'com.apple.Preferences',
      'env': {'ZIEL': 'Allgemein'},
      'onFlowStart': ['launchApp'],
      'onFlowComplete': [
        {'pressKey': 'home'},
      ],
      'commands': [
        {'tapOn': r'${ZIEL}'},
        {
          'evalScript': {'script': r'${output.x = 1}'},
        },
        {
          'repeat': {
            'while': {'true': r'${output.x < 3}'},
            'commands': ['scroll'],
          },
        },
      ],
    });
  });

  test(
    'accepts a flow without header',
    () => expect(parseFlow('- scroll'), {
      'commands': ['scroll'],
    }),
  );

  group('files', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync();
      Directory('${dir.path}/teil').createSync();
      File('${dir.path}/teil/a.yaml')
          .writeAsStringSync('appId: a\nenv: {X: 1, Y: 2}\n---\n- runScript: s.js\n- addMedia: [b.png]');
      File('${dir.path}/teil/s.js').writeAsStringSync('output.x = 1');
      File('${dir.path}/kreis.yaml').writeAsStringSync('- runFlow: kreis.yaml');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('includes flows and scripts relative to their folder', () {
      expect(parseFlow('- runFlow: {file: teil/a.yaml, env: {Y: 3}}', folder: dir.path)['commands'], [
        {
          'runFlow': {
            'file': 'teil/a.yaml',
            'appId': 'a',
            'env': {'X': 1, 'Y': 3},
            'commands': [
              {
                'runScript': {'file': 's.js', 'source': 'output.x = 1'},
              },
              {
                'addMedia': {
                  'files': ['${dir.path}/teil/b.png'],
                },
              },
            ],
          },
        },
      ]);
    });

    test('rejects a flow that includes itself', () {
      expect(() => parseFlow('- runFlow: kreis.yaml', folder: dir.path), throwsFormatException);
    });

    test('a flow in a subfolder may use its parent folder, but nothing above the top one', () {
      File('${dir.path}/gemeinsam.yaml').writeAsStringSync('- scroll');
      File('${dir.path}/teil/hoch.yaml').writeAsStringSync('- runFlow: ../gemeinsam.yaml');
      File('${dir.path}/teil/raus.yaml').writeAsStringSync('- runFlow: ../../x.yaml');
      expect(parseFlow('- runFlow: teil/hoch.yaml', folder: dir.path)['commands'], isNotEmpty);
      expect(
        () => parseFlow('- runFlow: teil/raus.yaml', folder: dir.path),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('außerhalb'))),
      );
    });

    test('rejects files outside the flow folder', () {
      expect(() => parseFlow('- runFlow: ../x.yaml', folder: dir.path), throwsFormatException);
      expect(() => parseFlow('- runScript: ../x.js', folder: dir.path), throwsFormatException);
      expect(() => parseFlow('- addMedia: [../x.png]', folder: dir.path), throwsFormatException);
    });
  });

  for (final (name, source) in [
    ('unknown command', '- foo: x'),
    ('nested unknown command', '- repeat: {times: 1, commands: [foo]}'),
    ('command iOS does not allow', '- clearState'),
    ('missing file', '- runFlow: fehlt.yaml'),
    ('empty', ''),
    ('broken yaml', '- tapOn: "x'),
  ]) {
    test('rejects $name', () => expect(() => parseFlow(source), throwsFormatException));
  }
}
