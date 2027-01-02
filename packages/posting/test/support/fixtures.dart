import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show TextRequestBody;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';

const ourPhoneId = '1279664105233186';
final ourNumber = PhoneNumberId.parse(ourPhoneId)!;
final anotherNumber = PhoneNumberId.parse('1000000000000001')!;
final ourNumbers = NumbersToPostFrom.of([ourNumber])!;

final toPerson = whatsAppPostEndpoint(
  ourNumber,
  ToPerson(WhatsAppPhoneNumber.parse('61400000000')!),
);
final toGroup = whatsAppPostEndpoint(
  ourNumber,
  ToGroup(GroupId.parse('HBgLMTY1MDM4Nzk0MzkVAgASGBQzQTRB')!),
);

final postShape = ordinary(WhatsAppLayout.post.shapeFor(ourNumbers));

/// [shape] as a post's; throws when it is another kind.
OrdinaryPostShape ordinary(PostShape shape) => switch (shape) {
  final OrdinaryPostShape shape => shape,
  final other => throw StateError('not a post\'s shape: $other'),
};

/// The body of each request [grant] lets the driver send to Meta.
List<JsonObject> sentUnder(GrantToPost grant) => switch (grant.sending) {
  PostSentAsWebRequests(:final requests) => [
    for (final request in requests)
      switch (request.proposed.body) {
        TextRequestBody(:final text) => JsonValue.decode(text).asObject(),
        final other => throw StateError('not a text body: $other'),
      },
  ],
  final other => throw StateError('not web requests: $other'),
};

/// The text of the message [body] sends.
String bodyText(JsonObject body) =>
    body.valueAtKeyFromData('text')!.asObject().string('body');
