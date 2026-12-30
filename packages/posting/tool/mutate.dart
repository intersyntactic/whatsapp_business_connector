/// Breaks each safeguard of the drawing loop and the layouts alone and runs its tests, in a
/// copy of the workspace, so nobody reads a broken file here. A mutant that
/// survives is a safeguard no test holds; one that is stale names code that
/// has moved; one that doesn't compile proves nothing.
///
///   dart run tool/mutate.dart   from packages/posting
library;

import 'dart:io';

typedef Mutant = ({String name, String file, String from, String to});

const _loop = 'lib/src/answer_drawing_requests.dart';
const _program = 'bin/whatsapp_business_post_drawing.dart';
const _layouts = 'lib/src/whatsapp_layouts.dart';
const _routing = 'lib/src/whatsapp_routing_fields.dart';
const _drawing = 'lib/src/whatsapp_post_drawing.dart';

const mutants = <Mutant>[
  (
    name: 'an answer extends nothing',
    file: _loop,
    from: '      previous: entry.id,\n',
    to: '',
  ),
  (
    name: 'an answered request is answered again',
    file: _loop,
    from: 'unanswered.remove(previous);',
    to: 'break;',
  ),
  (
    name: 'a new request is not answered',
    file: _loop,
    from: 'case final Entry request when caughtUp:\n        await answer(request);',
    to: 'case Entry() when caughtUp:\n        break;',
  ),
  (
    name: 'a refusal about one chain stops it',
    file: _loop,
    from: "log('ERROR: drawing request \$id: the answer was refused: \$why');",
    to: 'throw SenderTableRefusesAnswers(why);',
  ),
  (
    name: 'a kind the table does not give is passed over',
    file: _loop,
    from: 'RefusedKindForUser() ||',
    to: 'RefusedWithoutDetail(reason: RefusalWithoutDetail.tooLarge) ||',
  ),
  (
    name: 'a kind that may not follow is passed over',
    file: _loop,
    from: 'RefusalWithoutDetail.kindMayNotFollow',
    to: 'RefusalWithoutDetail.tooLarge',
  ),
  (
    name: 'a bug drawing one post stops it',
    file: _loop,
    from: '} on Object catch (e) {',
    to: '} on Exception catch (e) {',
  ),
  (
    name: 'the bug\'s message is logged',
    file: _loop,
    from: r'${e.runtimeType} drawing it',
    to: r'$e StateError drawing it',
  ),
  (
    name: 'an answer that may not be in is passed over',
    file: _loop,
    from: 'throw AnswerMayOrMayNotBeIn(entry.id, why);',
    to: 'log(why);',
  ),
  (
    name: 'an answer names another entry',
    file: _loop,
    from: 'drawingRequest: id,',
    to: 'drawingRequest: request.proposal,',
  ),
  (
    name: 'a refused read is tried again for ever',
    file: _program,
    from: 'ReadRefused() || SenderTableRefusesAnswers() => 78,',
    to: 'SenderTableRefusesAnswers() => 78,',
  ),
  (
    name: 'a relative socket path is taken',
    file: _program,
    from: ".startsWith('/')",
    to: '.isNotEmpty',
  ),
  (
    name: 'a layout posts from any number',
    file: _layouts,
    from: "              'oneOf': [for (final id in numbers.ids) id.value],\n",
    to: '',
  ),
  (
    name: 'a layout lets a connector say who a message goes to',
    file: _layouts,
    from: "'to': {'pinned': WhatsAppPin.to.wire},",
    to: "'to': {'place': {'name': 'to', 'takes': 'text', 'mayBeLeftOut': false}},",
  ),
  (
    name: 'a layout lets a connector say the whole text object',
    file: _layouts,
    from: "'takes': 'text',",
    to: "'takes': 'json',",
  ),
  (
    name: 'a notice keeps its formatting characters',
    file: _layouts,
    from: "'escape': _noMarkdown,",
    to: "'escape': <String, Object?>{},",
  ),
  (
    name: 'only a routing field at the top is seen',
    file: _routing,
    from: '[...path, key]',
    to: '[key]',
  ),
  (
    name: 'any shape at all is drawn for',
    file: _drawing,
    from: 'WhatsAppLayout.of(shape) == null',
    to: 'shape.maxRequestsPerPost < 1',
  ),
];

enum Verdict { killed, survived, stale, doesNotCompile }

Future<void> main() async {
  final copy = Directory.systemTemp.createTempSync('mutate');
  try {
    _copyWorkspace(Directory('../..'), copy);
    final package = '${copy.path}/packages/posting';
    final got = await Process.run('dart', [
      'pub',
      'get',
      '--enforce-lockfile',
    ], workingDirectory: copy.path);
    if (got.exitCode != 0) throw StateError('pub get: ${got.stderr}');
    var held = true;
    for (final mutant in mutants) {
      final verdict = await _try(mutant, package);
      held = held && verdict == Verdict.killed;
      stdout.writeln('${verdict.name.padRight(14)}  ${mutant.name}');
    }
    exitCode = held ? 0 : 1;
  } finally {
    copy.deleteSync(recursive: true);
  }
}

Future<Verdict> _try(Mutant mutant, String package) async {
  final file = File('$package/${mutant.file}');
  final source = file.readAsStringSync();
  if (mutant.from.allMatches(source).length != 1) return Verdict.stale;
  file.writeAsStringSync(source.replaceFirst(mutant.from, mutant.to));
  try {
    final compiled = await Process.run('dart', [
      'compile',
      'kernel',
      '-o',
      '$package/.dart_tool/mutant.dill',
      _program,
    ], workingDirectory: package);
    if (compiled.exitCode != 0) return Verdict.doesNotCompile;
    final tested = await Process.run('dart', [
      'test',
      '--fail-fast',
    ], workingDirectory: package);
    return tested.exitCode == 0 ? Verdict.survived : Verdict.killed;
  } finally {
    file.writeAsStringSync(source);
  }
}

/// Copies [from]'s sources into [to], without what git or a build made.
void _copyWorkspace(Directory from, Directory to) {
  const left = {'.git', '.claude', '.dart_tool', 'build'};
  for (final entity in from.listSync(followLinks: false)) {
    final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (left.contains(name)) continue;
    if (entity is Directory) {
      _copyWorkspace(entity, Directory('${to.path}/$name')..createSync());
    } else if (entity is File) {
      entity.copySync('${to.path}/$name');
    }
  }
}
