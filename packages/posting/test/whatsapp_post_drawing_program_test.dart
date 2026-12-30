import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:test/test.dart';

import '../bin/whatsapp_business_post_drawing.dart' as program;
import 'support/fixtures.dart';

/// whatsapp-business-post-drawing's contract for sign-off: each layout,
/// limited to the numbers given.
void main() {
  Future<(int, String, String)> run(List<String> args) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = await program.run(
      args,
      environment: const {},
      out: out,
      err: err,
    );
    return (code, out.toString(), err.toString());
  }

  for (final layout in WhatsAppLayout.values) {
    test('`shape ${layout.stableName}` prints that layout for the numbers '
        'given', () async {
      final (code, out, err) = await run([
        'shape',
        layout.stableName,
        ourNumber.value,
        anotherNumber.value,
      ]);
      expect((code, err), (0, ''));
      expect(
        PostShape.fromJson(JsonValue.decode(out)),
        layout.shapeFor(NumbersToPostFrom.of([ourNumber, anotherNumber])!),
      );
    });
  }

  test('anything else is a usage error, printing no layout', () async {
    for (final args in [
      ['send'],
      ['shape'],
      ['shape', 'post'],
      ['shape', 'card', ourPhoneId],
      ['shape', 'post', '+61 400 000 000'],
      ['shape', 'post', ourPhoneId, ourPhoneId],
    ]) {
      final (code, out, err) = await run(args);
      expect((code, out), (64, ''), reason: '$args');
      expect(err, contains('usage'));
    }
  });
}
