/// How the session records each message whatsapp_client hands over: one
/// `whatsapp-linked-event` entry per message, its translation in the head
/// and the [LinkedDelivery] after it, written before the client may take
/// the message as handled.
library;

import 'dart:async';

import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show SenderWritableKind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

import 'linked_delivery.dart';
import 'lid_pairs.dart';
import 'linked_event_translator.dart';

/// Writes an entry of [kind] holding [body], as [LogbookWriter.write] does.
typedef WritesEntry = Future<WriteResult> Function(
  SenderWritableKind kind,
  List<int> body,
);

/// Asks WhatsApp about users, as [Client.lookUpUsers] does.
typedef LooksUpUsers = Future<List<UserSyncEntry>> Function(
  UserSyncLookup lookup,
  List<UserAtServerJid> users,
);

/// The LID behind each of [phoneNumbers] that WhatsApp answered for, keyed
/// by phone number; a number it didn't answer for is missing.
typedef LooksUpLids = Future<Map<UserAtServerJid, UserAtServerJid>> Function(
  List<UserAtServerJid> phoneNumbers,
);

/// How long a message waits on a LID lookup before it is recorded without
/// one. Short beside the client's own 75 s, since every later message waits
/// behind this one.
const Duration lidLookupTimeout = Duration(seconds: 5);

/// Looks up LIDs with [lookUpUsers]. A lookup that fails, is refused, or
/// takes longer than [timeout] answers nothing, so the message is recorded
/// under the phone number as it was before lookups: a lost pair costs a
/// LID, while a lookup that held the message would stop every message
/// after it.
LooksUpLids lidsLookedUpWith(
  LooksUpUsers lookUpUsers, {
  Duration timeout = lidLookupTimeout,
}) => (phoneNumbers) async {
  try {
    final entries = await lookUpUsers(
      UserSyncLookup.userInfo,
      phoneNumbers,
    ).timeout(timeout);
    return {for (final entry in entries) entry.user: ?entry.lid};
  } on Exception {
    return const {};
  }
};

/// The logbook did not take a message's entry, so the client must not take
/// the message as handled: it sends no receipt, and the server hands the
/// message over again at the next login.
final class NotRecorded implements Exception {
  const NotRecorded(this.result);

  final WriteResult result;

  @override
  String toString() => 'not recorded: ${result.runtimeType}';
}

/// The `deliver` of a [MessageReceiver]: records each message received as
/// the account at [account], with [write], and returns only once it is
/// [Written] or [AlreadyRecorded]. Anything else throws [NotRecorded].
///
/// It learns phone-to-LID pairs into [pairs] from every message that gives
/// both forms. When a message names its chat or sender by a phone number
/// with no pair known, it asks with [lookUpLids] first; a query is safe
/// here, since the client reads its reply while this runs, but a send is
/// not, so nothing here ever sends.
Future<void> Function(ReceivedMessage message) recordReceived({
  required AccountAddresses account,
  required WritesEntry write,
  required LooksUpLids lookUpLids,
  LidPairs? pairs,
  DateTime Function() now = DateTime.now,
}) {
  final learned = (pairs ?? LidPairs())
    ..learnRecorded(account.phoneNumber, account.lid);
  return (message) async {
    learned
      ..learn(message.chat, message.chatInOtherForm)
      ..learn(message.sender, message.senderInOtherForm);
    final unpaired = {
      for (final (jid, otherForm) in [
        (message.chat, message.chatInOtherForm),
        (message.sender, message.senderInOtherForm),
      ])
        if (otherForm == null &&
            jid.server == JidServer.user &&
            learned.otherFormOf(jid) == null)
          UserAtServerJid(jid.user, JidServer.user),
    };
    if (unpaired.isNotEmpty) {
      final found = await lookUpLids(unpaired.toList());
      for (final MapEntry(key: phoneNumber, value: lid) in found.entries) {
        learned.learn(phoneNumber, lid);
      }
    }
    final event = RelayedEvent(
      source: whatsAppLinkedSource,
      receivedAt: now(),
      bytes: LinkedDelivery.of(message, account, pairs: learned).encode(),
    );
    final (kind, body) = encodeRelayedDelivery(
      event,
      translations: const LinkedEventTranslator().translate(event),
    );
    final result = await write(kind, body);
    switch (result) {
      case Written() || AlreadyRecorded():
        return;
      case NotTip() || WriteRefused() || WriteFailed() || Unanswered():
        throw NotRecorded(result);
    }
  };
}
