/// The fields of a Cloud API message that no layout may open to a connector's
/// contents.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        ACardKind,
        EachField,
        FixedPart,
        InAPost,
        ListEntry,
        ListPart,
        ObjectPart,
        OrdinaryPostShape,
        PinnedPart,
        PlacePart,
        TrajectoryPart,
        WhyPart;

/// Every field that says where a message goes, who sees it, who it is from
/// or what kind it is, from Meta's reference for
/// `POST /<phone_number_id>/messages` as read on 30 December 2026:
/// https://developers.facebook.com/documentation/business-messaging/whatsapp/reference/whatsapp-business-phone-number/message-api
///
/// Nothing else stops a layout from making a place of one: the flight
/// director doesn't know WhatsApp's fields.
const whatsAppRoutingFields = {
  'messaging_product',
  // Where it goes and who sees it. Meta sends to `recipient`, a user id, when
  // there is no `to`.
  'recipient_type', 'to', 'recipient',
  // Whose account it is from.
  'messaging_account_id',
  // The message it answers.
  'context',
  // What kind it is: a message of a type, or no message at all but a read
  // mark or a typing sign.
  'type', 'status', 'message_id', 'typing_indicator',
  // The kinds a text message is not, each a field of its own.
  'audio', 'contacts', 'document', 'image', 'interactive', 'location', 'pin',
  'reaction', 'sticker', 'template', 'video',
};

/// The [whatsAppRoutingFields] whose value in [shape]'s body is a connector's
/// to say, wholly or in part, at any depth. A layout has none.
Set<String> routingFieldsOpenedBy(OrdinaryPostShape shape) => {
  for (final (path, _) in placesIn(shape))
    ...path.toSet().intersection(whatsAppRoutingFields),
};

/// Each place in [shape]'s body, by the keys that lead to it. A list adds no
/// key.
List<(List<String>, PlacePart)> placesIn(OrdinaryPostShape shape) =>
    _placesIn(shape.body, const []).toList();

Iterable<(List<String>, PlacePart)> _placesIn(
  ListEntry<InAPost> part,
  List<String> path,
) sync* {
  switch (part) {
    case final PlacePart place:
      yield (path, place);
    case ObjectPart(:final fields):
      for (final MapEntry(:key, :value) in fields.entries) {
        yield* _placesIn(value.whenThere, [...path, key]);
      }
    case ListPart(:final entries):
      for (final entry in entries) {
        yield* _placesIn(entry, path);
      }
    case FixedPart() ||
        PinnedPart() ||
        TrajectoryPart() ||
        EachField<ACardKind>() ||
        WhyPart<ACardKind>():
      break; // our side's, or only ever in a card: nobody's to fill in
  }
}
