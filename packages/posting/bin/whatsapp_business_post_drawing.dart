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
/// refusing it), and 1 when it should be started again. On a nonzero exit
/// nothing is printed on stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:is_post_drawing_loop/is_post_drawing_loop.dart'
    show runPostDrawingLoop;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show PhoneNumberId, whatsAppPlatform;

final usage =
    'usage: whatsapp-business-post-drawing answer-requests\n'
    '       whatsapp-business-post-drawing shape <layout> '
    '<phone_number_id>...\n'
    'layouts: ${[for (final l in WhatsAppLayout.values) l.stableName].join(', ')}';

Future<void> main(List<String> args) async {
  final code = await run(
    args,
    environment: Platform.environment,
    out: stdout,
    err: stderr,
  );
  await stdout.flush();
  await stderr.flush();
  // With only exitCode set, the VM runs on while a socket is still open.
  exit(code);
}

/// The program, with its environment and streams given, so a test can stand in for them.
Future<int> run(
  List<String> args, {
  required Map<String, String> environment,
  required StringSink out,
  required StringSink err,
}) async {
  switch (args) {
    case ['answer-requests']:
      return runPostDrawingLoop(
        program: 'whatsapp-business-post-drawing',
        platform: whatsAppPlatform,
        draw: answerTo,
        environment: environment,
        log: err.writeln,
      );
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

/// [ids] as the numbers to post from; null when there are none, one is
/// repeated, or one isn't Meta's id for a number.
NumbersToPostFrom? _numbers(List<String> ids) {
  final read = [for (final id in ids) ?PhoneNumberId.parse(id)];
  return read.length == ids.length ? NumbersToPostFrom.of(read) : null;
}
