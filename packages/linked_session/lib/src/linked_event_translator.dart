/// The linked route's translator: what one message the session received is,
/// in the docking station's terms, from its [LinkedDelivery] alone.
///
/// - A text someone else sent, in a group or a one-to-one chat, is
///   [MessageSaid]. A one-to-one chat is always for the agent. In a group a
///   message is for the agent when it mentions the account, or quotes a
///   message the account sent, and otherwise is not.
/// - A message this account sent, from its phone or another device, is
///   [NothingToAdmit]: the agent must never hear itself.
/// - Every other kind of content (media, polls, votes, reactions, protocol
///   messages, Armadillo) is [NothingToAdmit] until a reading needs it; the
///   session keeps nothing of it.
/// - An entry that won't read, an address in a form this doesn't read, or
///   an id no event key holds, is [Unreadable].
///
/// A one-to-one chat is named by the other person's LID, so the same person
/// is one chat whichever form a stanza names them by; a phone number is used
/// only when the stanza gives no LID.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        ConversationKind,
        KnownAuthor,
        Quote,
        ReceivedText,
        SourceMessageId,
        UnknownAuthor,
        UserSaid;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';

import 'linked_content.dart';
import 'linked_delivery.dart';
import 'linked_jid.dart';

/// The source the session records under: kind `whatsapp-linked-event`.
final whatsAppLinkedSource = RelayedEventSource.parse('whatsapp-linked')!;

final class LinkedEventTranslator implements TranslatesRelayedEvents {
  const LinkedEventTranslator();

  @override
  RelayedEventSource get source => whatsAppLinkedSource;

  @override
  Translations translate(RelayedEvent event) {
    final LinkedDelivery delivery;
    try {
      delivery = LinkedDelivery.decode(event.bytes);
    } on FormatException {
      return Translations.one(const Unreadable());
    }
    return Translations.one(_translate(delivery));
  }

  static Translation _translate(LinkedDelivery d) {
    if (d.fromThisAccount) return const NothingToAdmit();
    final LinkedText said;
    switch (d.content) {
      case final LinkedText text:
        said = text;
      case LinkedNotText():
        return const NothingToAdmit();
    }

    final account = _Account.of(d);
    final chat = WhatsAppJid.parse(d.chat.value);
    final sender = _person(d.sender, d.senderInOtherForm);
    final id = LinkedMessageId.parse(d.id.value);
    final source = id == null ? null : SourceMessageId.parse(id.value);
    final key = id == null ? null : EventKey.parse(id.value);
    if (account == null ||
        chat == null ||
        sender == null ||
        source == null ||
        key == null) {
      return const Unreadable();
    }
    final isGroup = chat.server == WhatsAppJidServer.group;
    final address = isGroup ? chat : _person(d.chat, d.chatInOtherForm);
    if (address == null) return const Unreadable();
    final Quote? quote;
    switch (_quoteOf(said.quote, account, d)) {
      case _NoQuote():
        quote = null;
      case _QuoteUnreadable():
        return const Unreadable();
      case _Quoted(:final q):
        quote = q;
    }
    return Translated(
      MessageSaid(
        addressInExternalSystem: address.address,
        containingAddress: null,
        addressedTo: null,
        postEndpoint: null,
        conversationKind: isGroup
            ? ConversationKind.groupChat
            : ConversationKind.oneToOne,
        forTheAgent: isGroup
            ? _forTheAgentInAGroup(said, account)
            : WhetherForTheAgent.everyMessageHereIsForTheAgent,
        // A linked sender is a LID or a phone number, and neither says
        // whether a person or a program sends from it.
        byAPerson: WhetherSaidByAPerson.notKnown,
        key: key,
        node: UserSaid(
          author: sender.actor,
          source: source,
          text: ReceivedText.withBadCharactersReplaced(said.text),
          quotes: quote,
        ),
      ),
    );
  }

  /// Whether a group message is for the agent: it mentions the account, by
  /// its LID or its phone number, or it quotes a message the account sent.
  static WhetherForTheAgent _forTheAgentInAGroup(
    LinkedText said,
    _Account account,
  ) {
    if (said.mentions.any((m) => account.isThisAccount(m.jid))) {
      return WhetherForTheAgent.mentionsTheAgent;
    }
    if (account.isThisAccount(said.quote?.participant?.jid)) {
      return WhetherForTheAgent.quotesAPostOfTheAgents;
    }
    return WhetherForTheAgent.notForTheAgent;
  }

  /// [quote] in the docking station's terms. Its author is named the way
  /// the same person's own messages are, by LID for the message's own
  /// sender when the stanza gave both forms.
  ///
  /// A quote that names this account is recorded with its author unknown
  /// and no preview: the quoted words come from the quoting client, which
  /// can be anyone's, so they are never put down as the agent's own post.
  /// Whether it is for the agent is still read from it.
  static _QuoteRead _quoteOf(
    LinkedQuote? quote,
    _Account account,
    LinkedDelivery d,
  ) {
    if (quote == null) return const _NoQuote();
    final source = switch (LinkedMessageId.parse(quote.id.value)) {
      final id? => SourceMessageId.parse(id.value),
      null => null,
    };
    if (source == null) return const _QuoteUnreadable();
    final named = quote.participant?.jid;
    if (account.isThisAccount(named)) {
      return _Quoted(Quote(source: source, author: const UnknownAuthor(null)));
    }
    final senderNamed = WhatsAppJid.parse(d.sender.value);
    final WhatsAppJid? author = switch (named) {
      null => null,
      _ when named == senderNamed => _person(d.sender, d.senderInOtherForm),
      _ when named.server == WhatsAppJidServer.group => null,
      _ => named,
    };
    final preview = quote.preview;
    return _Quoted(
      Quote(
        source: source,
        author: switch (author) {
          final a? => KnownAuthor(a.actor),
          null => const UnknownAuthor(null),
        },
        preview: preview == null || preview.isEmpty
            ? null
            : ReceivedText.withBadCharactersReplaced(preview),
      ),
    );
  }

  /// A person named by [wire], or by [otherForm] when that is their LID: the
  /// LID when there is one, which names the person the same in every chat,
  /// else the phone number. Null unless the form used is a LID or phone
  /// number this reads.
  static WhatsAppJid? _person(WireText wire, WireText? otherForm) {
    final named = WhatsAppJid.parse(wire.value);
    final other = switch (otherForm) {
      final o? => WhatsAppJid.parse(o.value),
      null => null,
    };
    for (final jid in [named, other]) {
      if (jid?.server == WhatsAppJidServer.lid) return jid;
    }
    return named?.server == WhatsAppJidServer.phoneNumber ? named : null;
  }
}

/// The account the message was received as, by both its addresses.
final class _Account {
  const _Account(this.phoneNumber, this.lid);

  static _Account? of(LinkedDelivery d) => switch ((
    WhatsAppJid.parse(d.accountPhoneNumber.value),
    WhatsAppJid.parse(d.accountLid.value),
  )) {
    (final phone?, final lid?)
        when phone.server == WhatsAppJidServer.phoneNumber &&
            lid.server == WhatsAppJidServer.lid =>
      _Account(phone, lid),
    _ => null,
  };

  final WhatsAppJid phoneNumber;
  final WhatsAppJid lid;

  bool isThisAccount(WhatsAppJid? jid) => jid == phoneNumber || jid == lid;
}

/// What a message's context info says it quotes.
sealed class _QuoteRead {
  const _QuoteRead();
}

final class _NoQuote extends _QuoteRead {
  const _NoQuote();
}

final class _QuoteUnreadable extends _QuoteRead {
  const _QuoteUnreadable();
}

final class _Quoted extends _QuoteRead {
  const _Quoted(this.q);
  final Quote q;
}

extension on WireText {
  /// The address this names, when it is one this reads.
  WhatsAppJid? get jid => WhatsAppJid.parse(value);
}
