import 'dart:convert';
import 'dart:typed_data';

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_whatsapp_business_relay/is_whatsapp_business_relay.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show whatsAppPlatform;
import 'package:test/test.dart';

import 'support/fixtures.dart';

const translator = WhatsAppEventTranslator();

/// What the translator makes of one POST's [body], item by item.
List<Translation> translated(List<int> body) => translator
    .translate(
      RelayedEvent(
        source: whatsAppEventSource,
        bytes: Uint8List.fromList(body),
      ),
    )
    .items;

/// What a fresh translator makes of [body].
Translations translationsOf(List<int> body) =>
    // ignore: prefer_const_constructors, a translator of its own each time.
    WhatsAppEventTranslator().translate(
      RelayedEvent(
        source: whatsAppEventSource,
        bytes: Uint8List.fromList(body),
      ),
    );

/// One of each change a POST can hold that the translator says something of.
List<int> everyKindOfChange() => webhookBody([
  textMessageChange(id: 'wamid.A', text: 'in a group'),
  textMessageChange(id: 'wamid.B', inGroup: false),
  textMessageChange(id: 'wamid.C', replyTo: 'wamid.A'),
  statusChange(),
]);

MessageSaid saidOf(Translation t) => switch (t) {
  Translated(event: final MessageSaid said) => said,
  _ => fail('not something said: $t'),
};

void main() {
  test('a text in a group is something said there', () {
    final said = saidOf(
      translated(webhookBody([textMessageChange(id: 'wamid.A', text: 'hello')]))
          .single,
    );
    expect(
      said.addressInExternalSystem.value,
      'whatsapp-business:group:$groupId',
    );
    expect(said.containingAddress, isNull);
    expect(said.addressedTo?.value, 'whatsapp-business:number:$ourPhoneId');
    expect(said.conversationKind, ConversationKind.groupChat);
    expect(said.forTheAgent, WhetherForTheAgent.notKnown);
    expect(said.key.value, 'wamid.A');
    expect(
      said.node.author.value,
      'whatsapp-business:user:AU.1234567890123456789',
    );
    expect(said.node.source.value, 'wamid.A');
    expect(said.node.text.text, 'hello');
    expect(said.node.quotes, isNull);
  });

  test('a text outside a group is said in the chat with the number', () {
    final said = saidOf(
      translated(
        webhookBody([textMessageChange(id: 'wamid.A', inGroup: false)]),
      ).single,
    );
    expect(
      said.addressInExternalSystem.value,
      'whatsapp-business:chat:$ourPhoneId:AU.1234567890123456789',
    );
    expect(said.conversationKind, ConversationKind.oneToOne);
    expect(said.forTheAgent, WhetherForTheAgent.everyMessageHereIsForTheAgent);
  });

  group('where a post to the conversation goes', () {
    PostEndpoint? endpointOf(Map<String, Object?> change) =>
        saidOf(translated(webhookBody([change])).single).postEndpoint;

    Map<String, String> pinsOf(PostEndpoint to) => {
      for (final (name, value) in to.pins) name.value: value,
    };

    test('a group\'s posts go to the group, from the number it came to', () {
      final to = endpointOf(textMessageChange(id: 'wamid.A'))!;
      expect(to.platform, whatsAppPlatform);
      expect(pinsOf(to), {
        'phone_number_id': ourPhoneId,
        'recipient_type': 'group',
        'to': groupId,
      });
    });

    test('a one-to-one chat\'s posts go to the sender\'s phone number', () {
      final to = endpointOf(textMessageChange(id: 'wamid.A', inGroup: false))!;
      expect(to.platform, whatsAppPlatform);
      expect(pinsOf(to), {
        'phone_number_id': ourPhoneId,
        'recipient_type': 'individual',
        'to': '61400000000',
      });
    });

    test('a sender with no phone number has no endpoint, never their user '
        'id', () {
      expect(
        endpointOf(
          textMessageChange(id: 'wamid.A', inGroup: false, from: null),
        ),
        isNull,
      );
    });

    for (final from in [
      'AU.1234567890123456789',
      '+61400000000',
      '61 400 000 000',
      'not a number',
    ]) {
      test('a `from` of "$from" gives no endpoint', () {
        expect(
          endpointOf(
            textMessageChange(id: 'wamid.A', inGroup: false, from: from),
          ),
          isNull,
        );
      });
    }
  });

  test('whether a person said it is not known', () {
    final said = saidOf(
      translated(
        webhookBody([textMessageChange(id: 'wamid.A', inGroup: false)]),
      ).single,
    );
    expect(said.byAPerson, WhetherSaidByAPerson.notKnown);
  });

  test('one POST of several items is one translation each, in order', () {
    final items = translated(
      webhookBody([
        textMessageChange(id: 'wamid.A', text: 'first'),
        statusChange(),
        textMessageChange(id: 'wamid.B', text: 'second'),
      ]),
    );
    expect(items, hasLength(3));
    expect(saidOf(items[0]).key.value, 'wamid.A');
    expect(items[1], isA<NothingToAdmit>());
    expect(saidOf(items[2]).key.value, 'wamid.B');
  });

  test('a group id that is not one is unreadable, never a chat', () {
    expect(
      translated(
        webhookBody([textMessageChange(id: 'wamid.A', group: 'not a group')]),
      ).single,
      isA<Unreadable>(),
    );
  });

  for (final (name, id) in [
    ('longer than an event key holds', 'wamid.${'A' * 600}'),
    ('not printable ASCII', 'wamid.é'),
  ]) {
    test('a text whose message id is $name is unreadable, not dropped', () {
      expect(
        translated(webhookBody([textMessageChange(id: id)])).single,
        isA<Unreadable>(),
      );
    });
  }

  for (final timestamp in [
    '8640000000001',
    '-8640000000001',
    '9223372036854775',
    // Times 1000 wraps to 0: a date of 1970, not a throw.
    '-9223372036854775808',
  ]) {
    test('a timestamp of $timestamp is admitted with no time', () {
      final body = webhookBody([
        textMessageChange(id: 'wamid.A', timestamp: timestamp),
      ]);
      expect(saidOf(translated(body).single).node.text.text, 'hello');
      expect(WhatsAppDelivery.parse(body)!.messages.single.sentAt, isNull);
    });
  }

  test('a reply quotes its message by id, author unknown', () {
    final quote = saidOf(
      translated(
        webhookBody([textMessageChange(id: 'wamid.B', replyTo: 'wamid.A')]),
      ).single,
    ).node.quotes;
    expect(quote?.source.value, 'wamid.A');
    expect(quote?.author, isA<UnknownAuthor>());
  });

  test('a reply whose quoted id is not one is unreadable, never a quote of '
      'nothing', () {
    expect(
      translated(
        webhookBody([
          textMessageChange(id: 'wamid.B', replyTo: 'not a message id'),
        ]),
      ).single,
      isA<Unreadable>(),
    );
  });

  test('a status is nothing to admit', () {
    expect(
      translated(webhookBody([statusChange()])).single,
      isA<NothingToAdmit>(),
    );
  });

  test('a POST with no items is one nothing to admit', () {
    expect(translated(webhookBody([])).single, isA<NothingToAdmit>());
  });

  for (final MapEntry(key: name, value: written)
      in charactersNoJsonObjectMayHold.entries) {
    test('a text holding $name is said with U+FFFD in its place', () {
      final said = saidOf(translated(bodyWithTextHolding(written)).single);
      expect(said.node.text.text, 'a\uFFFDb');
    });
  }

  group('an event\'s address and key come from its delivery alone', () {
    test('the same delivery, translated twice, names the same ones', () {
      final body = everyKindOfChange();
      expect(
        compareEventIdentities(translationsOf(body), translationsOf(body)),
        isEmpty,
      );
    });

    test('a message names the same ones alone, batched with others, and '
        'after a status', () {
      final a = textMessageChange(id: 'wamid.A', text: 'hello');
      EventIdentity? identityOfA(List<Map<String, Object?>> changes) =>
          translationsOf(webhookBody(changes)).items
              .map(eventIdentityOf)
              .firstWhere((i) => i?.key.value == 'wamid.A');
      final alone = identityOfA([a]);
      expect(alone, isNotNull);
      expect(identityOfA([textMessageChange(id: 'wamid.B'), a]), alone);
      expect(identityOfA([statusChange(), a]), alone);
    });

    test('names only WhatsApp Business addresses and actors', () {
      final events = [
        for (final item in translationsOf(everyKindOfChange()).items)
          if (item case Translated(:final event)) event,
      ];
      expect(events, hasLength(3));
      for (final event in events) {
        expect(event.namesOnly(whatsAppPlatform), isTrue, reason: '$event');
      }
    });
  });

  test('bytes that are no webhook body are one unreadable', () {
    expect(translated(utf8.encode('not json')).single, isA<Unreadable>());
  });
}
