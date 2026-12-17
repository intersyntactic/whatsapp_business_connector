/// What the session records of one message it received: the message as
/// whatsapp_client handed it over, and the account it was received as, so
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

/// Text as WhatsApp sent it: an address or an id, 1 to 256 printable ASCII
/// characters. Only [parse] and [ofJid] make one.
final class WireText {
  const WireText._(this.value);

  final String value;

  /// [s], or null unless it is 1 to 256 printable ASCII characters.
  static WireText? parse(String s) =>
      _printable.hasMatch(s) ? WireText._(s) : null;

  /// [jid] with no device: `user@server`, as a chat or a person is named.
  static WireText ofJid(Jid jid) =>
      parse('${jid.user}@${jid.server.wire}') ??
      // A Jid's user and server are printable by construction.
      (throw ArgumentError.value(jid, 'jid', 'not printable'));

  static final _printable = RegExp(r'^[!-~]{1,256}$');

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

/// What a received message carried.
sealed class LinkedContent {
  const LinkedContent();

  factory LinkedContent._fromJson(JsonObject json) {
    final bytes = _base64(json.string('bytes'), json.path.named('bytes'));
    return switch (LinkedContentKind.parse(json.string('kind'))) {
      LinkedContentKind.e2e => E2EBytes(bytes),
      LinkedContentKind.armadillo => ArmadilloBytes(bytes),
      null => throw JsonFieldException.at(
        json.path.named('kind'),
        const WantedPhrase('e2e or armadillo'),
      ),
    };
  }

  /// The content's bytes, as its protobuf or payload was encoded.
  Uint8List get bytes;

  LinkedContentKind get _kind;

  JsonObject _toJson() =>
      JsonObject.of({'kind': _kind.wire, 'bytes': base64.encode(bytes)});
}

/// The kinds of [LinkedContent], as the envelope names them.
enum LinkedContentKind {
  e2e('e2e'),
  armadillo('armadillo');

  const LinkedContentKind(this.wire);

  final String wire;

  static LinkedContentKind? parse(String s) {
    for (final kind in values) {
      if (kind.wire == s) return kind;
    }
    return null;
  }
}

/// A waE2E Message protobuf, encoded.
final class E2EBytes extends LinkedContent {
  E2EBytes(Uint8List bytes) : bytes = Uint8List.fromList(bytes);

  @override
  final Uint8List bytes;

  @override
  LinkedContentKind get _kind => LinkedContentKind.e2e;
}

/// An Armadillo payload, which nothing reads yet.
final class ArmadilloBytes extends LinkedContent {
  ArmadilloBytes(Uint8List bytes) : bytes = Uint8List.fromList(bytes);

  @override
  final Uint8List bytes;

  @override
  LinkedContentKind get _kind => LinkedContentKind.armadillo;
}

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
  factory LinkedDelivery.of(
    ReceivedMessage message,
    AccountAddresses account,
  ) => LinkedDelivery._(
    accountPhoneNumber: account.phoneNumber,
    accountLid: account.lid,
    id: _wireOfClient(message.id.value),
    chat: WireText.ofJid(message.chat),
    chatInOtherForm: switch (message.chatInOtherForm) {
      final jid? => WireText.ofJid(jid),
      null => null,
    },
    sender: WireText.ofJid(message.sender),
    senderInOtherForm: switch (message.senderInOtherForm) {
      final jid? => WireText.ofJid(jid),
      null => null,
    },
    fromThisAccount: message.fromThisAccount,
    sentAt: message.sentAt?.toUtc(),
    part: message.part,
    phoneRequest: switch (message.phoneRequest) {
      final request? => _wireOfClient(request.value),
      null => null,
    },
    content: switch (message.content) {
      E2EContent(message: final e2e) => E2EBytes(e2e.writeToBuffer()),
      ArmadilloContent(:final payload) => ArmadilloBytes(payload),
    },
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
      content: LinkedContent._fromJson(json.object('content')),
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
        'content': content._toJson(),
      }),
    ),
  );
}

WireText _wireOfClient(String s) =>
    WireText.parse(s) ??
    (throw ArgumentError.value(s, 'id', 'not 1 to 256 printable characters'));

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

Uint8List _base64(String text, FieldPath at) {
  try {
    return base64.decode(text);
  } on FormatException {
    throw JsonFieldException.at(at, const WantedPhrase('base64'));
  }
}
