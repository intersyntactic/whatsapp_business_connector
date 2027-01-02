/// The WhatsApp relay's translator: what each message in a Cloud API webhook
/// POST is, in the docking station's terms, from that POST alone.
///
/// One translation per item, in the POST's order: each text message with an
/// author Meta names by user id, in a group or a one-to-one chat with the
/// business number, is a [MessageSaid]. Every status, every other message
/// type and every change of another kind is [NothingToAdmit]. A message the
/// parser couldn't read is one [Unreadable], which writes no entry: is_relay
/// logs it, naming its POST in the raw store.
///
/// A message that replies to another quotes it by id, with its author
/// unknown: the POST names only the quoted message, and the translator reads
/// nothing but the POST.
///
/// Each message names where a post to its conversation goes, an
/// is_whatsapp_business_vocabulary endpoint from the business number it came to: a
/// group's posts go to the group, a one-to-one chat's to the sender's phone
/// number. A sender Meta gives no digits-only phone number for, as for one
/// with a username, has no endpoint, so the flight director refuses a post
/// there: their user id is never a recipient, since Meta reads `to` as
/// digits and would send to the number the id's digits spell.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AddressInExternalSystem,
        ConversationKind,
        Quote,
        ReceivedText,
        SourceMessageId,
        UnknownAuthor,
        UserSaid;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show ActorId;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show
        GroupId,
        PhoneNumberId,
        ToGroup,
        ToPerson,
        whatsAppPlatformName,
        whatsAppPostEndpoint;

import 'whatsapp_delivery.dart';
import 'whatsapp_delivery_check.dart' show whatsAppEventSource;
import 'whatsapp_ids.dart';

final class WhatsAppEventTranslator implements TranslatesRelayedEvents {
  const WhatsAppEventTranslator();

  @override
  RelayedEventSource get source => whatsAppEventSource;

  @override
  Translations translate(RelayedEvent event) {
    final delivery = WhatsAppDelivery.parse(event.bytes);
    if (delivery == null) return Translations.one(const Unreadable());
    return Translations.of([
          for (final change in delivery.changes)
            ...switch (change) {
              MessagesChange(
                :final phoneNumberId,
                :final messages,
                :final leftOutAMessage,
                :final statuses,
              ) =>
                [
                  for (final m in messages) _translate(phoneNumberId, m),
                  if (leftOutAMessage) const Unreadable(),
                  for (final _ in statuses) const NothingToAdmit(),
                ],
              GroupChange() => [const NothingToAdmit()],
            },
        ]) ??
        Translations.one(const NothingToAdmit());
  }

  static Translation _translate(PhoneNumberId number, InboundMessage m) {
    final from = m.from;
    final text = m.text;
    if (from == null || text == null) return const NothingToAdmit();
    final author = whatsAppActor(from);
    final source = SourceMessageId.parse(m.id.value);
    final key = EventKey.parse(m.id.value);
    final addressedTo = businessNumberActor(number);
    final (address, kind, forTheAgent, postEndpoint) = switch (m.group) {
      final group? => (
        groupAddress(group),
        ConversationKind.groupChat,
        // A group delivers everyone's messages, and Meta's group webhook
        // carries no mentions, so whether this one is for the agent can't
        // be read from it.
        WhetherForTheAgent.notKnown,
        whatsAppPostEndpoint(number, ToGroup(group)),
      ),
      null => (
        chatAddress(number, from),
        ConversationKind.oneToOne,
        WhetherForTheAgent.everyMessageHereIsForTheAgent,
        switch (m.fromPhone) {
          final phone? => whatsAppPostEndpoint(number, ToPerson(phone)),
          null => null,
        },
      ),
    };
    // A text message whose ids don't parse is still a message, so it is
    // unreadable rather than nothing to admit.
    if ((author, source, key, address, addressedTo) case (
      final author?,
      final source?,
      final key?,
      final address?,
      final addressedTo?,
    )) {
      return Translated(
        MessageSaid(
          addressInExternalSystem: address,
          containingAddress: null,
          addressedTo: addressedTo,
          postEndpoint: postEndpoint,
          conversationKind: kind,
          forTheAgent: forTheAgent,
          // Meta's message webhook carries no flag for a bot sender.
          byAPerson: WhetherSaidByAPerson.notKnown,
          key: key,
          node: UserSaid(
            author: author,
            source: source,
            text: ReceivedText.withBadCharactersReplaced(text),
            quotes: switch (m.replyTo) {
              final quoted? => _quote(quoted),
              null => null,
            },
          ),
        ),
      );
    }
    return const Unreadable();
  }

  static Quote? _quote(WhatsAppMessageId id) => switch (SourceMessageId.parse(
    id.value,
  )) {
    final source? => Quote(source: source, author: const UnknownAuthor(null)),
    null => null,
  };
}

/// A person, by the business-scoped user id Meta names them by.
ActorId? whatsAppActor(WhatsAppUserId user) =>
    ActorId.parse('$whatsAppPlatformName:user:${user.value}');

/// The business number itself, as what a message was sent to.
ActorId? businessNumberActor(PhoneNumberId number) =>
    ActorId.parse('$whatsAppPlatformName:number:${number.value}');

/// A group, which is the same group whichever number is in it.
AddressInExternalSystem? groupAddress(GroupId group) =>
    AddressInExternalSystem.parse('$whatsAppPlatformName:group:${group.value}');

/// A one-to-one chat: one person and one business number.
AddressInExternalSystem? chatAddress(
  PhoneNumberId number,
  WhatsAppUserId user,
) => AddressInExternalSystem.parse(
  '$whatsAppPlatformName:chat:${number.value}:${user.value}',
);
