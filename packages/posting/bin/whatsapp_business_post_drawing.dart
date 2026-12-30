/// WhatsApp's post drawing.
///
///     whatsapp-business-post-drawing answer-requests
///     whatsapp-business-post-drawing shape <layout> <phone_number_id>...
///
/// `answer-requests` is the program a service runs: it answers each of the
/// flight director's WhatsApp drawing requests in the logbook, and never
/// returns while the logbook is there. It holds no Meta token and opens
/// nothing but the logbook's two sockets, absolute paths, both required:
///
///     LOGBOOK_READ_SOCKET, LOGBOOK_WRITE_SOCKET
///
/// The sender table must let its user read
/// `drawing-request.whatsapp-business`, and read and write
/// `answer-to-drawing-request.whatsapp-business`.
///
/// `shape` prints a layout's JSON, as an agency's rules hold it for sign-off:
/// `post`, `post-with-link-previews` or `notice`, limited to the business
/// numbers given, which are the agency's to say. Each is Meta's id for a
/// number, never the phone number itself.
///
/// Exit: 0 printed; 64 usage. `answer-requests` exits 78 when starting it
/// again would stop it the same way (a setting missing, or the sender table
/// refusing it), and 1 when the logbook went away, to be started again. On a
/// nonzero exit nothing is printed on stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:is_logbook_client/is_logbook_client.dart'
    show LogbookReader, LogbookWriter, ReadRefused;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show PhoneNumberId;

final usage =
    'usage: whatsapp-business-post-drawing answer-requests\n'
    '       whatsapp-business-post-drawing shape <layout> '
    '<phone_number_id>...\n'
    'layouts: ${[for (final l in WhatsAppLayout.values) l.stableName].join(', ')}';

// exitCode, not exit(): the VM then exits after stdout has flushed.
Future<void> main(List<String> args) async => exitCode = await run(
  args,
  environment: Platform.environment,
  out: stdout,
  err: stderr,
);

/// The program, with its environment and streams given, so a test can stand in for them.
Future<int> run(
  List<String> args, {
  required Map<String, String> environment,
  required StringSink out,
  required StringSink err,
}) async {
  switch (args) {
    case ['answer-requests']:
      return _answerRequests(environment, err);
    case ['shape', final name, ...final ids]:
      final layout = WhatsAppLayout.named(name);
      final numbers = _numbers(ids);
      if (layout == null || numbers == null) {
        err.writeln(usage);
        return 64;
      }
      out.write(jsonEncode(layout.shapeFor(numbers).toJson()));
      return 0;
    default:
      err.writeln(usage);
      return 64;
  }
}

Future<int> _answerRequests(
  Map<String, String> environment,
  StringSink err,
) async {
  const reads = 'LOGBOOK_READ_SOCKET';
  const writes = 'LOGBOOK_WRITE_SOCKET';
  for (final name in const [reads, writes]) {
    if (!(environment[name] ?? '').startsWith('/')) {
      err.writeln(
        'whatsapp-business-post-drawing: $name is not an absolute path',
      );
      return 78;
    }
  }
  try {
    await answerDrawingRequests(
      subscribe: (kinds) =>
          LogbookReader(environment[reads]!).subscribe(kinds: kinds),
      write: LogbookWriter(environment[writes]!).write,
      log: err.writeln,
    );
    err.writeln('whatsapp-business-post-drawing: the logbook closed');
    return 1;
  } on Exception catch (e) {
    err.writeln('whatsapp-business-post-drawing: $e');
    return switch (e) {
      ReadRefused() || SenderTableRefusesAnswers() => 78,
      _ => 1,
    };
  }
}

/// [ids] as the numbers to post from; null when there are none, one is
/// repeated, or one isn't Meta's id for a number.
NumbersToPostFrom? _numbers(List<String> ids) {
  final read = [for (final id in ids) ?PhoneNumberId.parse(id)];
  return read.length == ids.length ? NumbersToPostFrom.of(read) : null;
}
