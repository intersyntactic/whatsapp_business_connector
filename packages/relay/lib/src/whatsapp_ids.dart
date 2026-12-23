/// The ids Meta's webhooks carry, each read once at the wire into a type
/// that only a valid value can be. A business number's id, a group's id and
/// a phone number are is_whatsapp_business_vocabulary's, since a post is addressed by
/// them too.
library;

export 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show GroupId, PhoneNumberId, WhatsAppPhoneNumber;

/// A message's id, `wamid.` and then Meta's base64: the same for a message
/// and every status about it, and for a redelivery of either.
final class WhatsAppMessageId {
  const WhatsAppMessageId._(this.value);

  final String value;

  static WhatsAppMessageId? parse(String s) =>
      _id.hasMatch(s) ? WhatsAppMessageId._(s) : null;

  static final _id = RegExp(r'^wamid\.[A-Za-z0-9+/=_-]{1,256}$');

  @override
  bool operator ==(Object other) =>
      other is WhatsAppMessageId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// A WhatsApp user's business-scoped user id (`user_id`, `from_user_id`):
/// who they are to this business, and present even when Meta withholds
/// their phone number because they use a username.
final class WhatsAppUserId {
  const WhatsAppUserId._(this.value);

  final String value;

  static WhatsAppUserId? parse(String s) =>
      _id.hasMatch(s) ? WhatsAppUserId._(s) : null;

  static final _id = RegExp(r'^[\x21-\x7e]{1,128}$');

  @override
  bool operator ==(Object other) =>
      other is WhatsAppUserId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
