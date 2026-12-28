import 'dart:convert';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';
import 'package:test/test.dart';

import '../bin/whatsapp_business_post_drawing.dart' as program;

/// whatsapp-business-post-drawing's contract: the candidate shape for sign-off, and
/// a drawing by hand.
void main() {
  final to = whatsAppPostEndpoint(
    PhoneNumberId.parse('1279664105233186')!,
    ToGroup(GroupId.parse('HBgLMTY1MDM4Nzk0MzkVAgASGBQzQTRB')!),
  );

  Future<(int, String, String)> run(
    List<String> args, {
    String stdin = '',
    Map<String, String> environment = const {},
  }) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = await program.run(
      args,
      environment: environment,
      input: Stream.value(utf8.encode(stdin)),
      out: out,
      err: err,
    );
    return (code, out.toString(), err.toString());
  }

  String request({String text = 'eggs and milk'}) => jsonEncode({
    'shape': whatsAppCloudShape.toJson(),
    'to': encodePostEndpoint(to),
    'trajectory': 'a' * 64,
    'drawingRequest': 'b' * 64,
    'content': encodePostContent(PostContent(text: PostText.parse(text)!)),
  });

  test('`shape` prints the candidate shape', () async {
    final (code, out, err) = await run(['shape']);
    expect((code, err), (0, ''));
    expect(PostShape.fromJson(JsonValue.decode(out)).id, whatsAppCloudShape.id);
  });

  test('`shape --link-previews` prints the variant with previews on', () async {
    final (code, out, _) = await run(['shape', '--link-previews']);
    expect(code, 0);
    expect(out, contains('"preview_url":{"literal":true}'));
  });

  test('`draw` prints the drawn post', () async {
    final (code, out, err) = await run(['draw'], stdin: request());
    expect((code, err), (0, ''));
    final drawn = AnswerToDrawingRequest.fromJson(JsonValue.decode(out));
    expect(drawn, isA<DrawnPost>());
    expect(
      (drawn as DrawnPost).bodies.single.toJson(), // cast-ok: just checked
      containsPair('to', 'HBgLMTY1MDM4Nzk0MzkVAgASGBQzQTRB'),
    );
  });

  test('`draw` prints a refusal for a post too long', () async {
    final (code, out, _) = await run([
      'draw',
    ], stdin: request(text: 'a' * 50000));
    expect(code, 0);
    expect(jsonDecode(out), containsPair('refused', 'too-long'));
  });

  test('a request that doesn\'t read is 65, printing nothing', () async {
    final (code, out, err) = await run(['draw'], stdin: '{"shape": 1}');
    expect((code, out), (65, ''));
    expect(err, contains('stdin'));
  });

  test('anything else is a usage error', () async {
    final (code, out, err) = await run(['send']);
    expect((code, out), (64, ''));
    expect(err, contains('usage'));
  });
}
