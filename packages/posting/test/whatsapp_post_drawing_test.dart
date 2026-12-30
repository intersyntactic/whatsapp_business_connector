import 'dart:math';

import 'package:checked_json/checked_json.dart' show JsonObject, JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_posting/is_whatsapp_business_posting.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

final trajectory = TrajectoryId.parse('a' * 64)!;
final post = EntryId.parse('b' * 64)!;

PostContent contentOf(String text, {String? footer}) => PostContent(
  text: PostText.parse(text)!,
  footer: footer == null ? null : PostText.parse(footer)!,
);

AnswerToDrawingRequest draw(PostContent content, {OrdinaryPostShape? shape}) =>
    drawWhatsAppPost(
      shape: shape ?? postShape,
      trajectory: trajectory,
      drawingRequest: post,
      content: content,
    );

/// The messages sent for [content]: each request's body as the flight
/// director's own grant writes it.
List<JsonObject> granted(
  PostContent content, {
  OrdinaryPostShape? shape,
  PostEndpoint? to,
}) {
  final answer = draw(content, shape: shape);
  if (answer is! DrawnPost) fail('not drawn: $answer');
  final grant = OrdinaryPostGrant.of(
    shape: shape ?? postShape,
    to: to ?? toPerson,
    asAccount: Account.parse('enspyr')!,
    trajectory: trajectory,
    drawn: answer,
  );
  if (grant == null) fail('the flight director would refuse it');
  return sentUnder(grant);
}

WhyNotDrawn? refusal(AnswerToDrawingRequest answer) => switch (answer) {
  RefusedToDraw(:final why) => why,
  DrawnPost() => null,
};

void main() {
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

    test('under the link-previews layout asks for previews', () {
      final shape = ordinary(
        WhatsAppLayout.postWithLinkPreviews.shapeFor(ourNumbers),
      );
      final bodies = granted(contentOf('see https://x.example'), shape: shape);
      expect(
        bodies.single.valueAtKeyFromData('text')!.toJson(),
        containsPair('preview_url', true),
      );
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
    test('when the post needs more than ten messages, with how many', () {
      expect(granted(contentOf('a' * (4096 * 10))), hasLength(10));
      expect(
        refusal(draw(contentOf('a' * (4096 * 10 + 1)))),
        TooManyMessages.of(11),
      );
    });

    test('counts the footer\'s messages too', () {
      expect(
        refusal(draw(contentOf('a' * (4096 * 10), footer: 'f'))),
        TooManyMessages.of(11),
      );
    });

    test('for a shape that is none of this connector\'s layouts', () {
      for (final change in <Map<String, Object?>>[
        {'platform': 'slack'},
        {'driver': 'another-driver'},
        {
          'post': {
            'body': {
              'object': {
                'to': {'pinned': 'to'},
                'recipient_type': {'pinned': 'recipient_type'},
                'text': {
                  'place': {
                    'name': 'text',
                    'takes': 'text',
                    'mayBeLeftOut': false,
                  },
                },
              },
            },
            'maxRequestsPerPost': 10,
          },
        },
      ]) {
        final shape = ordinary(
          PostShape.fromJson(
            JsonValue.parse({...postShape.toJson().toJson(), ...change}),
          ),
        );
        expect(
          refusal(draw(contentOf('hi'), shape: shape)),
          const UnknownShape(),
          reason: '$change',
        );
      }
    });

    test('names the trajectory and the request it answers', () {
      final answer = draw(contentOf('a' * 50000));
      expect(answer.trajectory, trajectory);
      expect(answer.drawingRequest, post);
    });
  });
}
