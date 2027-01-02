/// The Cloud API ids a post is addressed by, each read once at the wire into
/// a type that only a valid value can be.
library;

/// A business phone number's id on the Cloud API: digits, never the phone
/// number itself. The number a post is sent from.
final class PhoneNumberId {
  const PhoneNumberId._(this.value);

  final String value;

  static PhoneNumberId? parse(String s) =>
      _digits.hasMatch(s) ? PhoneNumberId._(s) : null;

  static final _digits = RegExp(r'^[0-9]{5,30}$');

  @override
  bool operator ==(Object other) =>
      other is PhoneNumberId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// A group's id, as Meta names it in `group_id` and as `to` when the
/// business sends to the group.
final class GroupId {
  const GroupId._(this.value);

  final String value;

  static GroupId? parse(String s) => _id.hasMatch(s) ? GroupId._(s) : null;

  static final _id = RegExp(r'^[A-Za-z0-9+/=_-]{1,256}$');

  @override
  bool operator ==(Object other) => other is GroupId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// A phone number as Meta writes a `wa_id`: E.164 without the `+`, 7 to 15
/// digits (Niue's and Tokelau's are 7) and nothing else. The only thing a post to one person can name
/// as `to`. Meta strips every non-digit from `to` and sends to what is
/// left, so a user id such as `AU.1234567890123456789` there would reach
/// whoever owns the number its digits spell: anything but bare digits is
/// refused here, before it can be a recipient.
final class WhatsAppPhoneNumber {
  const WhatsAppPhoneNumber._(this.value);

  final String value;

  static WhatsAppPhoneNumber? parse(String s) =>
      _digits.hasMatch(s) ? WhatsAppPhoneNumber._(s) : null;

  static final _digits = RegExp(r'^[1-9][0-9]{6,14}$');

  @override
  bool operator ==(Object other) =>
      other is WhatsAppPhoneNumber && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
