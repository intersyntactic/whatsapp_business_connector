import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

final trajectory = TrajectoryId.parse('a' * 64)!;

/// The post layout with [change] made to the fields of its message.
OrdinaryPostShape changed(void Function(Map<String, Object?> fields) change) {
  final fields = <String, Object?>{
    'messaging_product': {'fixed': 'whatsapp'},
    'recipient_type': {'pinned': 'recipient_type'},
    'to': {'pinned': 'to'},
    'type': {'fixed': 'text'},
    'text': {
      'object': {
        'body': place('text'),
        'preview_url': {'fixed': false},
      },
    },
  };
  change(fields);
  return ordinary(
    PostShape.fromJson(
      JsonValue.parse(<String, Object?>{
        ...postShape.toJson().toJson(),
        'post': {
          'body': {'object': fields},
          'maxRequestsPerPost': 10,
        },
      }),
    ),
  );
}

Map<String, Object?> place(String name, {String takes = 'text'}) => {
  'place': {'name': name, 'takes': takes, 'mayBeLeftOut': false},
};

void main() {
  group('every layout', () {
    for (final layout in WhatsAppLayout.values) {
      final shape = layout.shapeFor(ourNumbers);

      test('${layout.stableName} posts through the web driver to Meta, for a '
          'person or a group', () {
        expect(shape.platform, whatsAppPlatform);
        expect(shape.driver.name, 'web-driver');
        expect(shape.pinNames.map((p) => p.value).toSet(), {
          'phone_number_id',
          'recipient_type',
          'to',
        });
        expect(shape.admits(toPerson), isTrue);
        expect(shape.admits(toGroup), isTrue);
        final web = switch (shape.delivery) {
          final PostAsWebRequests web => web,
          final other => fail('not web requests: $other'),
        };
        final address = web.address.filledIn(toPerson.pinned);
        expect(address?.origin.toString(), 'https://graph.facebook.com');
        expect(address?.path.toString(), '/v27.0/$ourPhoneId/messages');
        expect(web.response.toJson().toJson(), {
          'refusingStatuses': [400, 401, 403, 404, 429],
          'createdAt': ['messages', 0, 'id'],
        });
      });

      test('${layout.stableName} posts from the agency\'s numbers and no '
          'other', () {
        final fromAnother = whatsAppPostEndpoint(
          anotherNumber,
          ToPerson(WhatsAppPhoneNumber.parse('61400000000')!),
        );
        expect(shape.admits(fromAnother), isFalse);
        final both = layout.shapeFor(
          NumbersToPostFrom.of([ourNumber, anotherNumber])!,
        );
        expect(both.admits(fromAnother), isTrue);
        expect(both.admits(toPerson), isTrue);
        expect(both.id, isNot(shape.id));
      });

      test('${layout.stableName} is found by its name, and known again from a '
          'rules file whatever its numbers', () {
        expect(WhatsAppLayout.named(layout.stableName), layout);
        final signed = PostShape.fromJson(
          JsonValue.parse(shape.toJson().toJson()),
        );
        expect(signed.id, shape.id);
        expect(WhatsAppLayout.of(signed), layout);
      });
    }

    test('has a name of its own, which stays as it is', () {
      expect(WhatsAppLayout.values.map((l) => l.stableName), [
        'post',
        'post-with-link-previews',
        'notice',
      ]);
      expect(WhatsAppLayout.named('card'), isNull);
    });
  });

  test('the numbers are never none and never repeat', () {
    expect(NumbersToPostFrom.of([]), isNull);
    expect(NumbersToPostFrom.of([ourNumber, ourNumber]), isNull);
  });

  test('a shape that takes any number, or was changed, is no layout', () {
    final json = postShape.toJson().toJson();
    final anyNumber = PostShape.fromJson(
      JsonValue.parse(<String, Object?>{
        ...json,
        'webRequests': {
          'address': {
            'base': {'literal': 'https://graph.facebook.com/'},
            'segments': [
              {'literal': 'v27.0'},
              {'pinned': 'phone_number_id'},
              {'literal': 'messages'},
            ],
          },
          'response': {
            'refusingStatuses': [400, 401, 403, 404, 429],
            'createdAt': ['messages', 0, 'id'],
          },
        },
      }),
    );
    expect(WhatsAppLayout.of(anyNumber), isNull);
    expect(WhatsAppLayout.of(changed((_) {})), WhatsAppLayout.post);
    expect(
      WhatsAppLayout.of(changed((f) => f['type'] = {'fixed': 'image'})),
      isNull,
    );
  });

  group('no layout opens a field that routes a message', () {
    for (final layout in WhatsAppLayout.values) {
      test(layout.stableName, () {
        switch (layout.shapeFor(ourNumbers)) {
          case final OrdinaryPostShape shape:
            expect(routingFieldsOpenedBy(shape), isEmpty);
            // Stricter than the list: the text's body, as text, is the only
            // place there is.
            final (path, place) = placesIn(shape).single;
            expect(path, ['text', 'body']);
            expect(place.takes, PlaceTakes.text);
          case NoticeShape(): // has no places, by type
            break;
          case final other:
            fail('a kind of layout this connector has none of: $other');
        }
      });
    }

    for (final field in whatsAppRoutingFields) {
      test('a layout that opens $field is caught', () {
        expect(
          routingFieldsOpenedBy(changed((f) => f[field] = place('opened'))),
          contains(field),
        );
      });
    }

    test('one opened inside an object or a list is caught', () {
      expect(
        routingFieldsOpenedBy(
          changed(
            (f) => f['context'] = {
              'object': {'message_id': place('quoted')},
            },
          ),
        ),
        {'context', 'message_id'},
      );
      expect(
        routingFieldsOpenedBy(
          changed(
            (f) => f['contacts'] = {
              'list': [place('someone', takes: 'json')],
            },
          ),
        ),
        {'contacts'},
      );
    });

    test('one opened on the last message only, or that may be left out, is '
        'caught', () {
      expect(
        routingFieldsOpenedBy(
          changed(
            (f) => f['recipient'] = {'onLastMessageOnly': place('someone')},
          ),
        ),
        {'recipient'},
      );
      expect(
        routingFieldsOpenedBy(
          changed(
            (f) => f['recipient'] = {
              'place': {'name': 'x', 'takes': 'text', 'mayBeLeftOut': true},
            },
          ),
        ),
        {'recipient'},
      );
    });
  });

  group('the notice', () {
    final notice = switch (WhatsAppLayout.notice.shapeFor(ourNumbers)) {
      final NoticeShape shape => shape,
      final other => throw StateError('not a notice: $other'),
    };

    /// The message the flight director sends to say [sentence].
    JsonObject? said(
      String sentence, {
      TurnAfterRefusal turn = TurnAfterRefusal.goesOn,
    }) {
      final grant = NoticeGrant.of(
        shape: notice,
        to: toPerson,
        asAccount: Account.parse('enspyr')!,
        trajectory: trajectory,
        notice: RefusalNotice(sentence: PostText.parse(sentence)!, turn: turn),
      );
      return grant == null ? null : sentUnder(grant).single;
    }

    test('is the sentence, whole, as a plain text message, whatever becomes '
        'of the turn', () {
      for (final turn in TurnAfterRefusal.values) {
        expect(said('That post was not allowed.', turn: turn)?.toJson(), {
          'messaging_product': 'whatsapp',
          'recipient_type': 'individual',
          'to': '61400000000',
          'type': 'text',
          'text': {'body': 'That post was not allowed.', 'preview_url': false},
        });
      }
    });

    test('holds none of WhatsApp\'s formatting characters', () {
      expect(bodyText(said('*a* _b_ ~c~ `d` > e')!), '∗a∗ ＿b＿ ∼c∼ ˋdˋ › e');
    });

    test('takes a sentence as long as a message and no longer', () {
      expect(said('*' * 4096), isNotNull);
      expect(said('a' * 4097), isNull);
    });
  });
}
