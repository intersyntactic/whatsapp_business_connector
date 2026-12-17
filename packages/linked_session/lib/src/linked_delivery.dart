/// What the session records of one message it received: who sent it where,
/// what it said as [LinkedContent], and the account it was received as, so
/// that the translator reads everything it needs from the entry alone.
///
/// Addresses and ids are kept as WhatsApp sent them, as [WireText]: the
/// session must record whatever arrives, and the translator is what holds
/// them to the forms it reads.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

import 'linked_content.dart';
import 'lid_pairs.dart';

/// Text as WhatsApp sent it, an address or an id, made safe to record:
/// any character outside printable ASCII, and `%`, is written as `%XX` of
/// its UTF-8 bytes, so whatever arrives can be recorded and the translator
/// decides whether it reads it. Only [parse] and [of] make one.
final class WireText {
  const WireText._(this.value);

  final String value;

  /// [s], or null unless it is 1 to 1024 printable ASCII characters.
  static WireText? parse(String s) =>
      _printable.hasMatch(s) ? WireText._(s) : null;

  /// [s] with every other character escaped, cut to 1024 characters; `%`
  /// alone when [s] is empty.
  static WireText of(String s) {
    final out = StringBuffer();
    for (final byte in utf8.encode(s)) {
      if (byte >= 0x21 && byte <= 0x7e && byte != 0x25) {
        out.writeCharCode(byte);
      } else {
        out.write('%${byte.toRadixString(16).padLeft(2, '0').toUpperCase()}');
      }
      if (out.length >= 1024) break;
    }
    final text = out.toString();
    return WireText._(
      text.isEmpty ? '%' : text.substring(0, text.length.clamp(1, 1024)),
    );
  }

  /// [jid] with no device: `user@server`, as a chat or a person is named.
  static WireText ofJid(Jid jid) => of('${jid.user}@${jid.server.wire}');

  static final _printable = RegExp(r'^[!-~]{1,1024}$');

  @override
  bool operator ==(Object other) => other is WireText && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// The account a session receives as, by both its addresses.
typedef AccountAddresses = ({WireText phoneNumber, WireText lid});

/// [account]'s two addresses, with no device.
AccountAddresses addressesOf(Account account) => (
  phoneNumber: WireText.ofJid(account.phoneNumberJid),
  lid: WireText.ofJid(account.lid),
);

/// One message the session received, and the account it received it as.
final class LinkedDelivery {
  const LinkedDelivery._({
    required this.accountPhoneNumber,
    required this.accountLid,
    required this.id,
    required this.chat,
    required this.chatInOtherForm,
    required this.sender,
    required this.senderInOtherForm,
    required this.fromThisAccount,
    required this.sentAt,
    required this.part,
    required this.phoneRequest,
    required this.content,
  });

  /// [message] as received by the account at [account].
  ///
  /// A form the stanza didn't give comes from [pairs] when it is known, so
  /// a message the phone sent, which names people by one form only, is
  /// still recorded under their LID.
  factory LinkedDelivery.of(
    ReceivedMessage message,
    AccountAddresses account, {
    LidPairs? pairs,
  }) => LinkedDelivery._(
    accountPhoneNumber: account.phoneNumber,
    accountLid: account.lid,
    id: WireText.of(message.id.value),
    chat: WireText.ofJid(message.chat),
    chatInOtherForm: switch (message.chatInOtherForm) {
      final jid? => WireText.ofJid(jid),
      null => pairs?.otherFormOf(message.chat),
    },
    sender: WireText.ofJid(message.sender),
    senderInOtherForm: switch (message.senderInOtherForm) {
      final jid? => WireText.ofJid(jid),
      null => pairs?.otherFormOf(message.sender),
    },
    fromThisAccount: message.fromThisAccount,
    sentAt: message.sentAt?.toUtc(),
    part: message.part,
    phoneRequest: switch (message.phoneRequest) {
      final request? => WireText.of(request.value),
      null => null,
    },
    content: LinkedContent.of(message.content),
  );

  /// [bytes] as a delivery, read strictly: a field missing, of the wrong
  /// type or malformed is a [FormatException].
  factory LinkedDelivery.decode(Uint8List bytes) {
    final json = JsonObject.decode(utf8.decode(bytes));
    final account = json.object('account');
    return LinkedDelivery._(
      accountPhoneNumber: _wire(
        account.raw('phoneNumber'),
        account.path.named('phoneNumber'),
      ),
      accountLid: _wire(account.raw('lid'), account.path.named('lid')),
      id: _wire(json.raw('id'), json.path.named('id')),
      chat: _wire(json.raw('chat'), json.path.named('chat')),
      chatInOtherForm: _wireOrNull(
        json.raw('chatInOtherForm'),
        json.path.named('chatInOtherForm'),
      ),
      sender: _wire(json.raw('sender'), json.path.named('sender')),
      senderInOtherForm: _wireOrNull(
        json.raw('senderInOtherForm'),
        json.path.named('senderInOtherForm'),
      ),
      fromThisAccount: json.boolean('fromThisAccount'),
      sentAt: switch (json.stringOrNull('sentAt')) {
        final s? =>
          DateTime.tryParse(s)?.toUtc() ??
              (throw JsonFieldException.at(
                json.path.named('sentAt'),
                const WantedPhrase('a time'),
              )),
        null => null,
      },
      part: json.integerOrNull('part'),
      phoneRequest: _wireOrNull(
        json.raw('phoneRequest'),
        json.path.named('phoneRequest'),
      ),
      content: LinkedContent.fromJson(json.object('content')),
    );
  }

  /// This account's address under its phone number.
  final WireText accountPhoneNumber;

  /// This account's address under its LID.
  final WireText accountLid;

  final WireText id;

  /// The other person, a group, or for a message this account sent from
  /// another device, its recipient.
  final WireText chat;

  /// [chat] in its other form, a LID for a phone number or the other way
  /// round, when the stanza gave it.
  final WireText? chatInOtherForm;

  /// Who sent it, with no device.
  final WireText sender;

  final WireText? senderInOtherForm;

  final bool fromThisAccount;

  final DateTime? sentAt;

  /// Which part of its stanza it was; null for one the phone sent.
  final int? part;

  /// The request this answers, when the account's phone sent it.
  final WireText? phoneRequest;

  final LinkedContent content;

  /// The delivery as the bytes an entry holds.
  Uint8List encode() => utf8.encode(
    jsonEncode(
      JsonObject.of({
        'account': JsonObject.of({
          'phoneNumber': accountPhoneNumber.value,
          'lid': accountLid.value,
        }),
        'id': id.value,
        'chat': chat.value,
        'chatInOtherForm': ?chatInOtherForm?.value,
        'sender': sender.value,
        'senderInOtherForm': ?senderInOtherForm?.value,
        'fromThisAccount': fromThisAccount,
        'sentAt': ?sentAt?.toIso8601String(),
        'part': ?part,
        'phoneRequest': ?phoneRequest?.value,
        'content': content.toJson(),
      }),
    ),
  );
}

WireText _wire(Object? raw, FieldPath at) =>
    _wireOrNull(raw, at) ??
    (throw JsonFieldException.at(at, const WantedPhrase('an address or id')));

WireText? _wireOrNull(Object? raw, FieldPath at) {
  if (raw == null) return null;
  if (raw case final String text) {
    if (WireText.parse(text) case final wire?) return wire;
  }
  throw JsonFieldException.at(at, const WantedPhrase('an address or id'));
}
