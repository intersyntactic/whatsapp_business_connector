/// WhatsApp's post drawing.
///
///     whatsapp-business-post-drawing answer-requests
///     whatsapp-business-post-drawing shape [--link-previews]
///     whatsapp-business-post-drawing draw < request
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
/// `shape` prints the candidate post shape's JSON, link previews off unless
/// asked for, as a rules file would hold it for sign-off.
///
/// `draw` draws one post by hand. It reads one JSON object on stdin,
///
///     {"shape": <post shape>, "to": <post endpoint>,
///      "trajectory": <hex>, "drawingRequest": <entry id hex>,
///      "content": <post content>}
///
/// each as is_conversation_vocabulary writes it, and prints the answer, a
/// drawn post or a refusal to draw, as `AnswerToDrawingRequest.toJson` writes
/// it.
///
/// Exit: 0 printed; 64 usage; 65 stdin not a request. `answer-requests`
/// exits 78 when starting it again would stop it the same way (a setting
/// missing, or the sender table refusing it), and 1 when the logbook went
/// away, to be started again. On a nonzero exit nothing is printed on stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostShape, decodePostContent, decodePostEndpoint;
import 'package:is_logbook_client/is_logbook_client.dart'
    show LogbookReader, LogbookWriter, ReadRefused;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';

const usage =
    'usage: whatsapp-business-post-drawing answer-requests\n'
    '       whatsapp-business-post-drawing shape [--link-previews]\n'
    '       whatsapp-business-post-drawing draw < request';

// exitCode, not exit(): the VM then exits after stdout has flushed.
Future<void> main(List<String> args) async => exitCode = await run(
  args,
  environment: Platform.environment,
  input: stdin,
  out: stdout,
  err: stderr,
);

/// The program, with its environment and streams given, so a test can stand in for them.
Future<int> run(
  List<String> args, {
  required Map<String, String> environment,
  required Stream<List<int>> input,
  required StringSink out,
  required StringSink err,
}) async {
  switch (args) {
    case ['answer-requests']:
      return _answerRequests(environment, err);
    case ['shape']:
      out.write(jsonEncode(whatsAppCloudShapeJson()));
      return 0;
    case ['shape', '--link-previews']:
      out.write(jsonEncode(whatsAppCloudShapeJson(linkPreviews: true)));
      return 0;
    case ['draw']:
      return _draw(input, out, err);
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

Future<int> _draw(
  Stream<List<int>> input,
  StringSink out,
  StringSink err,
) async {
  final String raw;
  try {
    raw = await input.transform(const Utf8Decoder()).join();
  } on FormatException {
    err.writeln('whatsapp-business-post-drawing: stdin is not UTF-8');
    return 65;
  }
  try {
    final answer = JsonValue.decode(raw).asObject().strictly(
      (r) => drawWhatsAppPost(
        shape: PostShape.fromJson(r.value('shape')),
        to: decodePostEndpoint(r.value('to')),
        trajectory: _parsed(r.value('trajectory'), TrajectoryId.parse),
        drawingRequest: _parsed(r.value('drawingRequest'), EntryId.parse),
        content: decodePostContent(r.value('content')),
      ),
    );
    out.write(jsonEncode(answer.toJson()));
    return 0;
  } on FormatException catch (e) {
    // A JsonFieldException is one, naming the path to the fault.
    err.writeln('whatsapp-business-post-drawing: stdin: ${e.message}');
    return 65;
  }
}

/// [json]'s string read by [parse]; a [FormatException] when it isn't one.
T _parsed<T>(JsonValue json, T? Function(String) parse) =>
    parse(json.asString()) ??
    (throw FormatException('${json.path} is not a lower-case hex id'));
