/// WhatsApp's post drawing, by hand: until the flight director's allow entry
/// has a wire form, nothing reads the logbook for grants, so this prints what
/// the drawing program will answer.
///
///     whatsapp-business-post-drawing shape [--link-previews]
///     whatsapp-business-post-drawing draw < request
///
/// `shape` prints the candidate post shape's JSON, link previews off unless
/// asked for, as a rules file would hold it for sign-off.
///
/// `draw` reads one JSON object on stdin,
///
///     {"shape": <post shape>, "to": <post endpoint>,
///      "trajectory": <hex>, "post": <entry id hex>,
///      "content": <post content>}
///
/// each as is_conversation_vocabulary writes it, and prints the answer,
/// a drawn post or a refusal to draw, as `AnswerToPostGrant.toJson` writes it.
///
/// Exit: 0 printed; 64 usage; 65 stdin not a request. On a nonzero exit
/// nothing is printed on stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostShape, decodePostContent, decodePostEndpoint;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';

const usage =
    'usage: whatsapp-business-post-drawing shape [--link-previews]\n'
    '       whatsapp-business-post-drawing draw < request';

// exitCode, not exit(): the VM then exits after stdout has flushed.
Future<void> main(List<String> args) async =>
    exitCode = await run(args, input: stdin, out: stdout, err: stderr);

/// The program, with its streams given, so a test can stand in for them.
Future<int> run(
  List<String> args, {
  required Stream<List<int>> input,
  required StringSink out,
  required StringSink err,
}) async {
  switch (args) {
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
        post: _parsed(r.value('post'), EntryId.parse),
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
