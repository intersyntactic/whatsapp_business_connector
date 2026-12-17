/// How the session records each message whatsapp_client hands over: one
/// `whatsapp-linked-event` entry per message, its translation in the head
/// and the [LinkedDelivery] after it, written before the client may take
/// the message as handled.
library;

import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show SenderWritableKind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

import 'linked_delivery.dart';
import 'linked_event_translator.dart';

/// Writes an entry of [kind] holding [body], as [LogbookWriter.write] does.
typedef WritesEntry = Future<WriteResult> Function(
  SenderWritableKind kind,
  List<int> body,
);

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
/// the account at [account], with [write], and returns only once it is [Written] or
/// [AlreadyRecorded]. Anything else throws [NotRecorded].
Future<void> Function(ReceivedMessage message) recordReceived({
  required AccountAddresses account,
  required WritesEntry write,
  DateTime Function() now = DateTime.now,
}) => (message) async {
  final event = RelayedEvent(
    source: whatsAppLinkedSource,
    receivedAt: now(),
    bytes: LinkedDelivery.of(message, account).encode(),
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
