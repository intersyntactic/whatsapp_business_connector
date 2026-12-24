/// Deletes each guard alone, runs the tests, and restores the file. A
/// mutant the tests don't kill is a guard no test holds; one whose code it
/// can't find (`??`) has gone stale and needs its anchor rewritten.
///
///   dart run tool/mutate.dart [package root, default: the current folder]
library;

import 'dart:io';

typedef Mutant = ({String name, String file, String from, String to});

const mutants = <Mutant>[
  (
    name: 'undecodable handshake query not caught',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: '  } on FormatException {\n    log(',
    to: '  } on IOException {\n    log(',
  ),
  (
    name: 'handshake waits for the body',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: "    HandshakeRefused() => _answerRaw(req, '403 Forbidden', '', flushWithin),",
    to: "    HandshakeRefused() => req.drain<void>().then((_) => _answerRaw(req, '403 Forbidden', '', flushWithin)),",
  ),
  (
    name: 'handshake log leaks the query',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: "    HandshakeRefused() => 'whatsapp relay: handshake 403',",
    to: r"    HandshakeRefused() => 'whatsapp relay: handshake 403 ${req.uri.query}',",
  ),
  (
    name: 'a noncharacter refuses the whole POST',
    file: 'lib/src/whatsapp_delivery.dart',
    from: 'JsonObject.decodeReplacingNonInterchangeCharacters(',
    to: 'JsonObject.decode(',
  ),
  (
    name: 'header signature check deleted',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: "if (presented == null || !presented.startsWith('sha256=')) {",
    to: 'if (presented == null) {',
  ),
  (
    name: 'any method is the handshake',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: "method == 'GET' && path",
    to: 'path',
  ),
  (
    name: 'signature check deleted',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: "    if (!secret.signed(body, vouched._header)) {\n      return const Refuse(RefusalStatus.unauthorized, 'signature mismatch');\n    }\n",
    to: '',
  ),
  (
    name: 'digest compare always true',
    file: 'lib/src/meta_secrets.dart',
    from: '    return diff == 0;\n  }\n\n  /// The 32',
    to: '    return true;\n  }\n\n  /// The 32',
  ),
  (
    name: 'sha256= prefix check deleted',
    file: 'lib/src/meta_secrets.dart',
    from: 'if (header == null || !header.startsWith(prefix)) return null;',
    to: 'if (header == null) return null;',
  ),
  (
    name: 'verify token check deleted',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: 'subscribing && tokenMatches &&',
    to: 'subscribing &&',
  ),
  (
    name: 'token length check deleted',
    file: 'lib/src/meta_secrets.dart',
    from: 'var diff = g.length ^ _bytes.length;',
    to: 'var diff = 0;',
  ),
  (
    name: 'subscribe mode check deleted',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: 'if (subscribing && tokenMatches',
    to: 'if (tokenMatches',
  ),
  (
    name: 'challenge shape check deleted',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: '&& _challenge.hasMatch(challenge)',
    to: '',
  ),
  (
    name: 'phone number check deleted',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: '    if (notOurs.isNotEmpty) {',
    to: '    if (notOurs.isNotEmpty && false) {',
  ),
  (
    name: 'a change naming no number passes',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: '        if (n != phoneNumberId) n?.toString() ?? \'none\',',
    to: '        if (n != null && n != phoneNumberId) n.toString(),',
  ),
  (
    name: 'a body with no changes passes',
    file: 'lib/src/whatsapp_delivery_check.dart',
    from: '    if (named.isEmpty) {',
    to: '    if (named.isEmpty && false) {',
  ),
  (
    name: 'an unreadable entry is skipped',
    file: 'lib/src/whatsapp_delivery.dart',
    from: '        numbersNamed.add(null);',
    to: '',
  ),
  (
    name: 'malformed quoted id quotes nothing',
    file: 'lib/src/whatsapp_delivery.dart',
    from:
        "WhatsAppMessageId.parse(s) ??\n"
        "                (throw const FormatException('context.id: not a message id'))",
    to: 'WhatsAppMessageId.parse(s)',
  ),
];

Future<void> main(List<String> args) async {
  final root = args.isEmpty ? Directory.current.path : args.single;
  var survivors = 0;
  for (final m in mutants) {
    final file = File('$root/${m.file}');
    final src = file.readAsStringSync();
    final count = m.from.allMatches(src).length;
    if (count != 1) {
      stdout.writeln('??        ${m.name}: found ${count}x');
      survivors++;
      continue;
    }
    file.writeAsStringSync(src.replaceFirst(m.from, m.to));
    final ProcessResult r;
    try {
      r = await Process.run('dart', ['test'], workingDirectory: root);
    } finally {
      file.writeAsStringSync(src);
    }
    final killed = r.exitCode != 0;
    if (!killed) survivors++;
    stdout.writeln('${killed ? 'KILLED  ' : 'SURVIVED'}  ${m.name}');
  }
  exitCode = survivors == 0 ? 0 : 1;
}
