import 'dart:math';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';
import 'package:test/test.dart';

final trajectory = TrajectoryId.parse('a' * 64)!;
final post = EntryId.parse('b' * 64)!;
final enspyr = Account.parse('enspyr')!;
const ourPhoneId = '1279664105233186';
final from = PhoneNumberId.parse(ourPhoneId)!;
final toPerson = whatsAppPostEndpoint(
  from,
  ToPerson(WhatsAppPhoneNumber.parse('61400000000')!),
);
final toGroup = whatsAppPostEndpoint(
  from,
  ToGroup(GroupId.parse('HBgLMTY1MDM4Nzk0MzkVAgASGBQzQTRB')!),
);

PostContent contentOf(String text, {String? footer}) => PostContent(
  text: PostText.parse(text)!,
  footer: footer == null ? null : PostText.parse(footer)!,
);

AnswerToDrawingRequest draw(
  PostContent content, {
  PostShape? shape,
  PostEndpoint? to,
}) => drawWhatsAppPost(
  shape: shape ?? whatsAppCloudShape,
  to: to ?? toPerson,
  trajectory: trajectory,
  drawingRequest: post,
  content: content,
);

/// The bodies drawn, after checking the flight director would grant them:
/// [GrantToPost.of] is the check it runs.
List<JsonObject> granted(
  PostContent content, {
  PostShape? shape,
  PostEndpoint? to,
}) {
  final s = shape ?? whatsAppCloudShape;
  final endpoint = to ?? toPerson;
  final answer = draw(content, shape: s, to: endpoint);
  if (answer is! DrawnPost) fail('not drawn: $answer');
  final grant = GrantToPost.of(
    shape: s,
    to: endpoint,
    asAccount: enspyr,
    trajectory: trajectory,
    content: content,
    drawn: answer,
  );
  expect(grant, isNotNull, reason: 'the flight director would refuse it');
  return answer.bodies;
}

/// [shape]'s delivery as web requests, failing the test if it isn't.
PostAsWebRequests webRequestsOf(PostShape shape) => switch (shape.delivery) {
  final PostAsWebRequests web => web,
  final other => fail('not web requests: $other'),
};

String bodyText(JsonObject body) =>
    body.valueAtKeyFromData('text')!.asObject().string('body');

WhyNotDrawn? refusal(AnswerToDrawingRequest answer) => switch (answer) {
  RefusedToDraw(:final why) => why,
  DrawnPost() => null,
};

/// A variant of the candidate shape, as a rules file might sign one off:
/// its message object's fields with [change] made to them, and its
/// [escapeTables], extra [templates] and [platform].
PostShape variant(
  void Function(Map<String, Object?> message) change, {
  Map<String, Object?> escapeTables = const {'none': <String, Object?>{}},
  Map<String, Object?> templates = const {},
  String platform = 'whatsapp-business',
}) {
  final message = <String, Object?>{
    'messaging_product': {'literal': 'whatsapp'},
    'recipient_type': {'pinned': 'recipient_type'},
    'to': {'pinned': 'to'},
    'type': {'literal': 'text'},
    'text': {
      'object': {
        'body': {
          'text': {
            'escape': 'none',
            'maxLength': 4096,
            'nonEmpty': true,
            'source': 'post',
          },
        },
        'preview_url': {'literal': false},
      },
    },
  };
  change(message);
  return PostShape.fromJson(
    JsonValue.parse(<String, Object?>{
      ...whatsAppCloudShapeJson(),
      'platform': platform,
      'escapeTables': escapeTables,
      'templates': <String, Object?>{
        'message': {'object': message},
        ...templates,
      },
    }),
  );
}

void main() {
  group('the candidate shape', () {
    test('is the body Meta takes, link previews off', () {
      expect(whatsAppCloudShape.platform, whatsAppPlatform);
      expect(whatsAppCloudShape.pinNames.map((p) => p.value).toSet(), {
        'phone_number_id',
        'recipient_type',
        'to',
      });
      expect(whatsAppCloudShape.maxRequestsPerPost, 10);
      expect(whatsAppCloudShape.footerJoin?.text, '\n\n');
      expect(whatsAppCloudShape.driver.name, 'web-driver');
      final address = webRequestsOf(whatsAppCloudShape).address
          .filledIn(toPerson.pinned);
      expect(address?.origin.toString(), 'https://graph.facebook.com');
      expect(address?.path.toString(), '/v27.0/$ourPhoneId/messages');
    });

    test('takes both endpoints the relay records', () {
      expect(whatsAppCloudShape.admitsPins(toPerson.pinMap), isTrue);
      expect(whatsAppCloudShape.admitsPins(toGroup.pinMap), isTrue);
    });

    test('refuses only the 4xx Meta answers having created nothing', () {
      expect(webRequestsOf(whatsAppCloudShape).response.toJson().toJson(), {
        'refusingStatuses': [400, 401, 403, 404, 429],
        'createdAt': ['messages', 0, 'id'],
      });
    });

    test('reads back to the same shape, so its id is stable', () {
      final again = PostShape.fromJson(
        JsonValue.parse(whatsAppCloudShape.toJson().toJson()),
      );
      expect(again.id, whatsAppCloudShape.id);
    });
  });

  group('a drawn post', () {
    test('to one person is one message with the pinned values', () {
      final bodies = granted(contentOf('eggs and milk'));
      expect(bodies.single.toJson(), {
        'messaging_product': 'whatsapp',
        'recipient_type': 'individual',
        'to': '61400000000',
        'type': 'text',
        'text': {'body': 'eggs and milk', 'preview_url': false},
      });
    });

    test('to a group names the group', () {
      final bodies = granted(contentOf('hi all'), to: toGroup);
      expect(bodies.single.toJson(), containsPair('recipient_type', 'group'));
      expect(
        bodies.single.toJson(),
        containsPair('to', 'HBgLMTY1MDM4Nzk0MzkVAgASGBQzQTRB'),
      );
    });

    test('joins the footer to the text in one message, after a blank line', () {
      final bodies = granted(contentOf('the answer', footer: '— 1.2k tokens'));
      expect(bodies.map(bodyText), ['the answer\n\n— 1.2k tokens']);
    });

    test('puts the footer in a message of its own under a shape with no '
        'footer join', () {
      final noJoin = PostShape.fromJson(
        JsonValue.parse({...whatsAppCloudShapeJson()}..remove('footerJoin')),
      );
      final bodies = granted(
        contentOf('the answer', footer: '— 1.2k tokens'),
        shape: noJoin,
      );
      expect(bodies.map(bodyText), ['the answer', '— 1.2k tokens']);
    });

    test('carries the footer into the next message when the text fills '
        'one, the blank line dropped at the cut', () {
      final bodies = granted(contentOf('a' * 4096, footer: 'f'));
      expect(bodies.map(bodyText), ['a' * 4096, 'f']);
    });

    test('reads \\r\\n and a lone \\r as \\n', () {
      final bodies = granted(contentOf('one\r\ntwo\rthree'));
      expect(bodyText(bodies.single), 'one\ntwo\nthree');
    });

    test('cuts a long text at whitespace past halfway, no piece too long', () {
      final words = List.generate(1500, (i) => 'word$i').join(' ');
      final bodies = granted(contentOf(words));
      expect(bodies.length, greaterThan(1));
      for (final b in bodies) {
        expect(bodyText(b).length, lessThanOrEqualTo(4096));
      }
      for (final b in bodies.take(bodies.length - 1)) {
        expect(bodyText(b).length, greaterThan(2048));
      }
      expect(bodies.map(bodyText).join(' '), words);
    });

    test('never cuts an emoji in half', () {
      final emoji = '👍🏽' * 3000; // each one cluster of four code units
      final bodies = granted(contentOf(emoji));
      expect(bodies.map(bodyText).join(), emoji);
      for (final b in bodies) {
        expect(bodyText(b).length % 4, 0);
      }
    });

    test('cuts a cluster longer than a message between code points', () {
      final long = 'e${'́' * 5000}';
      final bodies = granted(contentOf(long));
      expect(bodies.map(bodyText).join(), long);
    });

    test('leaves out whitespace at a cut, never sending a blank piece', () {
      final text = '${'a' * 4096}${' ' * 5000}b';
      final bodies = granted(contentOf(text));
      expect(bodies.map(bodyText), ['a' * 4096, 'b']);
    });

    test('takes a link-previews variant, generically', () {
      final shape = PostShape.fromJson(
        JsonValue.parse(whatsAppCloudShapeJson(linkPreviews: true)),
      );
      final bodies = granted(contentOf('see https://x.example'), shape: shape);
      expect(
        bodies.single.valueAtKeyFromData('text')!.toJson(),
        containsPair('preview_url', true),
      );
    });

    test('fills a trajectory slot and escapes by the slot\'s table', () {
      final shape = variant(
        (m) {
          m['tag'] = {'trajectory': <String, Object?>{}};
          m['text'] = {
            'object': {
              'body': {
                'text': {
                  'escape': 'amp',
                  'maxLength': 12,
                  'nonEmpty': true,
                  'source': 'post',
                },
              },
            },
          };
        },
        escapeTables: {
          'amp': {'&': '&amp;'},
        },
      );
      final bodies = granted(contentOf('a & b & c & d'), shape: shape);
      expect(bodies.first.toJson(), containsPair('tag', trajectory.hex));
      for (final b in bodies) {
        expect(bodyText(b).length, lessThanOrEqualTo(12));
      }
      expect(bodies.map(bodyText).first, 'a &amp; b');
    });

    test('of any mix of text grants, under every cut', () {
      final random = Random(54);
      const parts = ['a', 'é', 'é', '👍🏽', ' ', '\n', '\r\n', '\r', '&'];
      for (var round = 0; round < 40; round++) {
        final text = StringBuffer('x');
        final n = random.nextInt(9000);
        for (var i = 0; i < n; i++) {
          text.write(parts[random.nextInt(parts.length)]);
        }
        granted(contentOf(text.toString(), footer: 'f'));
      }
    });
  });

  group('a refusal to draw', () {
    test('for a shape whose posts are not web requests', () {
      final json = {...whatsAppCloudShapeJson()}
        ..remove('webRequests')
        ..['toConversation'] = {'pinned': 'conversation'};
      final shape = PostShape.fromJson(JsonValue.parse(json));
      expect(
        refusal(draw(contentOf('hi'), shape: shape)),
        WhyNotDrawn.unknownShape,
      );
    });

    test('when the post needs more than ten messages', () {
      expect(
        refusal(draw(contentOf('a' * (4096 * 10 + 1)))),
        WhyNotDrawn.tooLong,
      );
    });

    test('counts the footer\'s messages too', () {
      expect(
        refusal(draw(contentOf('a' * (4096 * 10), footer: 'f'))),
        WhyNotDrawn.tooLong,
      );
    });

    test('when one character escapes longer than a message', () {
      final shape = variant(
        (m) => m['text'] = {
          'object': {
            'body': {
              'text': {
                'escape': 'long',
                'maxLength': 3,
                'nonEmpty': true,
                'source': 'post',
              },
            },
          },
        },
        escapeTables: {
          'long': {'&': '&amp;'},
        },
      );
      expect(refusal(draw(contentOf('&'), shape: shape)), WhyNotDrawn.tooLong);
    });

    test('for another platform\'s shape', () {
      final shape = variant((_) {}, platform: 'slack');
      expect(
        refusal(draw(contentOf('hi'), shape: shape)),
        WhyNotDrawn.unknownShape,
      );
    });

    test('for an endpoint of another platform', () {
      final slack = PostEndpoint.of(
        PlatformName.parse('slack')!,
        toPerson.pinMap,
      )!;
      expect(
        refusal(draw(contentOf('hi'), to: slack)),
        WhyNotDrawn.unknownShape,
      );
    });

    test('for an endpoint missing a pin the shape needs', () {
      final short = PostEndpoint.of(whatsAppPlatform, {
        WhatsAppPin.phoneNumberId.name: ourPhoneId,
        WhatsAppPin.to.name: '61400000000',
      })!;
      expect(
        refusal(draw(contentOf('hi'), to: short)),
        WhyNotDrawn.unknownShape,
      );
    });

    test('for a shape with two text slots', () {
      final shape = variant(
        (m) => m['caption'] = {
          'text': {
            'escape': 'none',
            'maxLength': 10,
            'nonEmpty': true,
            'source': 'post',
          },
        },
      );
      expect(
        refusal(draw(contentOf('hi'), shape: shape)),
        WhyNotDrawn.unknownShape,
      );
    });

    test('for a shape with a list', () {
      final shape = variant(
        (m) => m['parts'] = {
          'list': {
            'of': ['part'],
            'min': 0,
            'max': 1,
          },
        },
        templates: {
          'part': {'literal': 'p'},
        },
      );
      expect(
        refusal(draw(contentOf('hi'), shape: shape)),
        WhyNotDrawn.unknownShape,
      );
    });

    test('for a template that holds itself', () {
      final shape = variant(
        (m) => m['nested'] = {'template': 'loop'},
        templates: {
          'loop': {
            'object': {
              'again': {'template': 'loop'},
            },
          },
        },
      );
      expect(
        refusal(draw(contentOf('hi'), shape: shape)),
        WhyNotDrawn.unknownShape,
      );
    });

    test('names the trajectory and the request it answers', () {
      final answer = draw(contentOf('a' * 50000));
      expect(answer.trajectory, trajectory);
      expect(answer.drawingRequest, post);
    });
  });
}
