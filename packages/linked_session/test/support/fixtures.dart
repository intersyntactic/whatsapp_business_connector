import 'dart:convert';
import 'dart:typed_data';

import 'package:is_whatsapp_linked_session/is_whatsapp_linked_session.dart';
import 'package:whatsapp_client/wa_e2e.dart' as e2e;
import 'package:whatsapp_client/whatsapp_client.dart';

/// This account, by its phone number and its LID.
const ourPhone = '61400000001@s.whatsapp.net';
const ourLid = '900000000000001@lid';

/// Someone else, by phone number and LID.
const theirPhone = '61400000002@s.whatsapp.net';
const theirLid = '900000000000002@lid';

const groupJid = '120363000000000001@g.us';

final AccountAddresses ours = (
  phoneNumber: WireText.parse(ourPhone)!,
  lid: WireText.parse(ourLid)!,
);

/// A plain text message.
e2e.Message text(String body) => e2e.Message()..conversation = body;

/// A text message with context info: whom it mentions, what it quotes.
e2e.Message extended(
  String body, {
  List<String> mentions = const [],
  String? quotesId,
  String? quotesAuthor,
  String? quotedText,
}) {
  final context = e2e.ContextInfo()..mentionedJID.addAll(mentions);
  if (quotesId != null) context.stanzaID = quotesId;
  if (quotesAuthor != null) context.participant = quotesAuthor;
  if (quotedText != null) {
    context.quotedMessage = e2e.Message()..conversation = quotedText;
  }
  return e2e.Message()
    ..extendedTextMessage = (e2e.ExtendedTextMessage()
      ..text = body
      ..contextInfo = context);
}

/// A message as whatsapp_client hands it over.
ReceivedMessage received({
  String id = '3EB0AAAAAAAAAAAAAAAA',
  String chat = theirLid,
  String? chatInOtherForm,
  String sender = theirLid,
  String? senderInOtherForm,
  bool fromThisAccount = false,
  e2e.Message? message,
  DateTime? sentAt,
}) => ReceivedMessage(
  id: MessageId.parse(id)!,
  chat: Jid.parse(chat)!,
  sender: Jid.parse(sender)!,
  fromThisAccount: fromThisAccount,
  part: 0,
  content: E2EContent(message ?? text('hello')),
  sentAt: sentAt ?? DateTime.utc(2026, 12, 18, 6, 40),
  chatInOtherForm: switch (chatInOtherForm) {
    final j? => Jid.parse(j),
    null => null,
  },
  senderInOtherForm: switch (senderInOtherForm) {
    final j? => Jid.parse(j),
    null => null,
  },
);

/// [message] as the session records it, received by [ours].
Uint8List recorded(ReceivedMessage message) =>
    LinkedDelivery.of(message, ours).encode();

/// [bytes] with the JSON field [field] set to [value].
Uint8List withField(Uint8List bytes, String field, Object? value) {
  final json = jsonDecode(
    utf8.decode(bytes),
  ) as Map<String, Object?>; // cast-ok: the test's own encoding
  return utf8.encode(jsonEncode({...json, field: value}));
}
