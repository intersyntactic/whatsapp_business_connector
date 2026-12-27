import 'package:is_conversation_vocabulary/post_endpoint.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';
import 'package:test/test.dart';

void main() {
  final from = PhoneNumberId.parse('1279664105233186')!;

  Map<String, String> pinsOf(PostEndpoint to) => {
    for (final (name, value) in to.pins) name.value: value,
  };

  test(
    'the platform is named whatsapp, as the relay and the shapes write it',
    () {
      expect(whatsAppPlatform.value, 'whatsapp-business');
    },
  );

  test('a post to one person pins the number, individual, and their phone', () {
    final to = whatsAppPostEndpoint(
      from,
      ToPerson(WhatsAppPhoneNumber.parse('61400000000')!),
    );
    expect(to.platform, whatsAppPlatform);
    expect(pinsOf(to), {
      'phone_number_id': '1279664105233186',
      'recipient_type': 'individual',
      'to': '61400000000',
    });
  });

  test('a post to a group pins group and the group id', () {
    final to = whatsAppPostEndpoint(from, ToGroup(GroupId.parse('HBgLMTY1')!));
    expect(pinsOf(to), containsPair('recipient_type', 'group'));
    expect(pinsOf(to), containsPair('to', 'HBgLMTY1'));
  });

  group('a phone number is digits only, so a user id is never a recipient', () {
    for (final s in [
      'AU.1234567890123456789',
      '+61400000000',
      '61 400 000 000',
      '0400000000',
      '123456',
      '1234567890123456',
    ]) {
      test('"$s" is refused', () {
        expect(WhatsAppPhoneNumber.parse(s), isNull);
      });
    }

    for (final s in ['6834000', '61400000000', '123456789012345']) {
      test('"$s", 7 to 15 digits, is a phone number', () {
        expect(WhatsAppPhoneNumber.parse(s)?.value, s);
      });
    }
  });

  test('a phone number id is digits only', () {
    expect(PhoneNumberId.parse('12345'), isNotNull);
    expect(PhoneNumberId.parse('1234a'), isNull);
    expect(PhoneNumberId.parse('../x'), isNull);
  });
}
