/// The phone numbers and LIDs the session knows name the same person:
/// learned from the messages it receives, and from asking WhatsApp when a
/// message names someone by phone number alone, so that message can be
/// recorded under their LID.
///
/// Kept in memory only: after a restart the pairs are learned again. A
/// message recorded before its pair was known keeps the phone number, and
/// the logbook is never changed afterwards.
library;

import 'package:whatsapp_client/whatsapp_client.dart';

import 'linked_delivery.dart' show WireText;

final class LidPairs {
  final Map<WireText, WireText> _lidOfPhone = {};

  /// Learns from [a] and [b], when one is a phone number and the other a
  /// LID: two forms of one address, as a stanza or a lookup gives them.
  void learn(Jid? a, Jid? b) {
    if (a == null || b == null) return;
    switch ((a.server, b.server)) {
      case (JidServer.user, JidServer.lid):
        _lidOfPhone[WireText.ofJid(a)] = WireText.ofJid(b);
      case (JidServer.lid, JidServer.user):
        _lidOfPhone[WireText.ofJid(b)] = WireText.ofJid(a);
      case _:
        break;
    }
  }

  /// Learns that [phoneNumber] and [lid], already recorded forms, name one
  /// person: the account's own two addresses.
  void learnRecorded(WireText phoneNumber, WireText lid) =>
      _lidOfPhone[phoneNumber] = lid;

  /// [jid]'s other form: the LID learned for a phone number, or null.
  WireText? otherFormOf(Jid jid) =>
      jid.server == JidServer.user ? _lidOfPhone[WireText.ofJid(jid)] : null;
}
