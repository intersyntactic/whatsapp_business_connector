import 'dart:convert';
import 'dart:typed_data';

import 'package:is_relay/is_relay.dart';
import 'package:is_whatsapp_business_relay/is_whatsapp_business_relay.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

void main() {
  final secret = MetaAppSecret.parse(testSecret)!;
  final ours = PhoneNumberId.parse(ourPhoneId)!;
  final token = WebhookVerifyToken.parse('the-verify-token')!;

  group('the sign-up handshake', () {
    HandshakeAnswer answer(Map<String, String> query) =>
        answerHandshake(query: query, token: token);

    test('answers the challenge when the token matches', () {
      expect(
        answer({
          'hub.mode': 'subscribe',
          'hub.verify_token': 'the-verify-token',
          'hub.challenge': '1158201444',
        }),
        isA<HandshakeAccepted>().having(
          (a) => a.challenge,
          'challenge',
          '1158201444',
        ),
      );
    });

    test('refuses a wrong token', () {
      expect(
        answer({
          'hub.mode': 'subscribe',
          'hub.verify_token': 'the-verify-tokeN',
          'hub.challenge': '1158201444',
        }),
        isA<HandshakeRefused>(),
      );
    });

    test('refuses a token that is a prefix of the right one', () {
      expect(
        answer({
          'hub.mode': 'subscribe',
          'hub.verify_token': 'the-verify',
          'hub.challenge': '1',
        }),
        isA<HandshakeRefused>(),
      );
    });

    test('refuses a token that starts with the right one', () {
      expect(
        answer({
          'hub.mode': 'subscribe',
          'hub.verify_token': 'the-verify-tokenXYZ',
          'hub.challenge': '1',
        }),
        isA<HandshakeRefused>(),
      );
    });

    test('refuses no token', () {
      expect(
        answer({'hub.mode': 'subscribe', 'hub.challenge': '1'}),
        isA<HandshakeRefused>(),
      );
    });

    test('refuses a mode other than subscribe', () {
      expect(
        answer({
          'hub.mode': 'unsubscribe',
          'hub.verify_token': 'the-verify-token',
          'hub.challenge': '1',
        }),
        isA<HandshakeRefused>(),
      );
    });

    test('refuses a challenge that is not a short plain word', () {
      for (final challenge in ['', '<script>', 'a b', 'x' * 300]) {
        expect(
          answer({
            'hub.mode': 'subscribe',
            'hub.verify_token': 'the-verify-token',
            'hub.challenge': challenge,
          }),
          isA<HandshakeRefused>(),
          reason: challenge,
        );
      }
    });
  });

  group('a delivery', () {
    final alarms = <String>[];
    setUp(alarms.clear);
    final check = WhatsAppDeliveryCheck(
      secret: secret,
      phoneNumberId: ours,
      log: alarms.add,
    );
    final now = DateTime.utc(2026, 12, 18);

    /// What the check makes of [body] under [signature]: the headers' refusal
    /// when they refuse, else the body's verdict.
    Object decide(List<int> body, {String? signature}) {
      final header = signature ?? metaSignature(body);
      return switch (check.checkHeaders(
        DeliveryHeaders({'X-Hub-Signature-256': header}),
        now,
      )) {
        HeadersRefused(:final status) => status,
        HeadersVouch(:final vouched) => switch (check.checkBody(
          vouched,
          Uint8List.fromList(body),
        )) {
          Record() => 'record',
          Refuse(:final status) => status,
        },
      };
    }

    test('signed by Meta, for our number, is recorded whole', () {
      expect(decide(webhookBody([textMessageChange()])), 'record');
      expect(alarms, isEmpty);
    });

    test('a POST of several items is recorded as one', () {
      expect(
        decide(webhookBody([textMessageChange(id: 'wamid.A'), statusChange()])),
        'record',
      );
    });

    test('a repeat is recorded again: the station decides each key once', () {
      final body = webhookBody([textMessageChange()]);
      expect(decide(body), 'record');
      expect(decide(body), 'record');
    });

    group('the signature', () {
      test('refuses a body changed after signing', () {
        final body = webhookBody([textMessageChange(text: 'hello')]);
        final tampered = webhookBody([textMessageChange(text: 'hellO')]);
        expect(
          decide(tampered, signature: metaSignature(body)),
          RefusalStatus.unauthorized,
        );
      });

      test('refuses a signature made with another secret', () {
        final body = webhookBody([textMessageChange()]);
        expect(
          decide(body, signature: metaSignature(body, secret: 'not ours')),
          RefusalStatus.unauthorized,
        );
      });

      test('refuses no signature, or one not in sha256=<hex> form', () {
        final body = webhookBody([textMessageChange()]);
        final good = metaSignature(body);
        for (final header in [
          '',
          good.substring('sha256='.length),
          'sha1=${good.substring('sha256='.length)}',
          '${good}00',
          good.substring(0, good.length - 2),
          'sha256=${'z' * 64}',
        ]) {
          expect(
            decide(body, signature: header),
            RefusalStatus.unauthorized,
            reason: header,
          );
        }
      });

      test('the secret refuses a digest under any prefix but sha256=', () {
        final body = webhookBody([textMessageChange()]);
        final hex = metaSignature(body).substring('sha256='.length);
        expect(secret.signed(body, 'sha256=$hex'), isTrue);
        expect(secret.signed(body, 'sha999=$hex'), isFalse);
      });

      test('refuses a POST with no sha256= signature header, unread', () {
        for (final headers in [
          <String, String>{},
          {'X-Hub-Signature-256': 'sha1=${'0' * 40}'},
        ]) {
          expect(
            check.checkHeaders(DeliveryHeaders(headers), now),
            isA<HeadersRefused<MetaSignature>>(),
            reason: '$headers',
          );
        }
      });

      test('is checked before the body is read as JSON', () {
        // Not JSON at all, and unsigned: refused as unsigned, not as
        // unreadable, so nothing of a stranger's bytes is parsed.
        expect(
          decide(utf8.encode('{not json'), signature: 'sha256=${'0' * 64}'),
          RefusalStatus.unauthorized,
        );
      });
    });

    test('refuses a signed body that is not a webhook', () {
      expect(
        decide(utf8.encode('{"object": "page", "entry": []}')),
        RefusalStatus.badRequest,
      );
    });

    test('refuses a signed body that names a key twice', () {
      // Read last-wins, the second `object` would make this a webhook.
      final body = utf8.encode(
        '{"object": "page", '
        '"object": "whatsapp_business_account", "entry": []}',
      );
      expect(decide(body), RefusalStatus.badRequest);
    });

    test('refuses a POST for another of the account\'s numbers, with an '
        'alarm', () {
      final body = webhookBody([textMessageChange(phoneId: otherPhoneId)]);
      expect(decide(body), RefusalStatus.forbidden);
      expect(alarms.single, startsWith('alarm: '));
      expect(alarms.single, contains(otherPhoneId));
    });

    test('refuses a POST that mixes our number with another', () {
      final body = webhookBody([
        textMessageChange(),
        statusChange(phoneId: otherPhoneId),
      ]);
      expect(decide(body), RefusalStatus.forbidden);
    });

    group('records only when every change names our number', () {
      Map<String, Object?> groupChange(Map<String, Object?>? meta) => {
        'field': 'group_participants_update',
        'value': {
          'messaging_product': 'whatsapp',
          'metadata': ?meta,
          'groups': [
            {'group_id': groupId},
          ],
        },
      };

      test('records a group change for our number', () {
        expect(
          decide(webhookBody([groupChange(metadata(ourPhoneId))])),
          'record',
        );
      });

      test('refuses a group change for another number, with an alarm', () {
        expect(
          decide(webhookBody([groupChange(metadata(otherPhoneId))])),
          RefusalStatus.forbidden,
        );
        expect(alarms.single, contains(otherPhoneId));
      });

      test('refuses a group change that names no number', () {
        expect(
          decide(webhookBody([groupChange(null)])),
          RefusalStatus.forbidden,
        );
        expect(alarms.single, contains('none'));
      });

      test('refuses a messages change whose number is not a string', () {
        final body = webhookBody([
          {
            'field': 'messages',
            'value': {
              'metadata': {'phone_number_id': int.parse(otherPhoneId)},
              'messages': [
                {
                  'id': 'wamid.A',
                  'from_user_id': 'u',
                  'type': 'text',
                  'text': {'body': 'hi'},
                },
              ],
            },
          },
        ]);
        expect(decide(body), RefusalStatus.forbidden);
      });

      test('refuses a field this relay does not know, beside ours', () {
        final body = webhookBody([
          textMessageChange(),
          {
            'field': 'account_update',
            'value': {'phone_number': otherPhoneId},
          },
        ]);
        expect(decide(body), RefusalStatus.forbidden);
      });

      test('refuses an entry whose changes are not a list, beside ours', () {
        final body = utf8.encode(
          jsonEncode({
            'object': 'whatsapp_business_account',
            'entry': [
              {
                'id': '900000000000001',
                'changes': [textMessageChange()],
              },
              {'id': '900000000000002', 'changes': 'x'},
            ],
          }),
        );
        expect(decide(body), RefusalStatus.forbidden);
      });

      test('refuses a body with no changes at all', () {
        for (final body in [
          '{"object":"whatsapp_business_account","entry":[]}',
          '{"object":"whatsapp_business_account","entry":[{"changes":[]}]}',
        ]) {
          expect(
            decide(utf8.encode(body)),
            RefusalStatus.badRequest,
            reason: body,
          );
        }
      });
    });
  });

  group('the parse', () {
    test('reads a failed status as failed, with Meta\'s code', () {
      final body = webhookBody([
        statusChange(
          status: 'failed',
          errors: [
            {'code': 131047, 'title': 'Re-engagement message'},
          ],
        ),
      ]);
      final status = WhatsAppDelivery.parse(body)!.statuses.single;
      expect(status.state, DeliveryState.failed);
      expect(status.errorCodes, [131047]);
    });

    test('reads a group message\'s group, sender and text', () {
      final m = WhatsAppDelivery.parse(webhookBody([textMessageChange()]))!
          .messages
          .single;
      expect(m.group?.value, groupId);
      expect(m.from?.value, 'AU.1234567890123456789');
      expect(m.text, 'hello');
    });
  });

  group('which requests are the handshake', () {
    test('a GET on the webhook path is', () {
      expect(isHandshake('GET', '/whatsapp/webhook'), isTrue);
    });

    test('a POST, or a GET elsewhere, is not', () {
      expect(isHandshake('POST', '/whatsapp/webhook'), isFalse);
      expect(isHandshake('GET', '/'), isFalse);
      expect(isHandshake('GET', '/whatsapp/webhook/'), isFalse);
    });
  });
}
