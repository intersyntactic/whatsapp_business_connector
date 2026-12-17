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
///   messages, Armadillo) is [NothingToAdmit] until a reading needs it.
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
        QuotedAuthor,
        ReceivedText,
        SourceMessageId,
        UnknownAuthor,
        UserSaid;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:protobuf/protobuf.dart' show InvalidProtocolBufferException;
import 'package:whatsapp_client/wa_e2e.dart' as e2e;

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
    final e2e.Message message;
    switch (d.content) {
      case E2EBytes(:final bytes):
        try {
          message = e2e.Message.fromBuffer(bytes);
        } on InvalidProtocolBufferException {
          return const Unreadable();
        }
      case ArmadilloBytes():
        return const NothingToAdmit();
    }
    final (text, context) = _textOf(message);
    if (text == null) return const NothingToAdmit();

    final account = _Account.of(d);
    final chat = WhatsAppJid.parse(d.chat.value);
    final sender = _person(d.sender, d.senderInOtherForm);
    final source = SourceMessageId.parse(d.id.value);
    final key = EventKey.parse(d.id.value);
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
    switch (_quoteOf(context)) {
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
            ? _forTheAgentInAGroup(context, account)
            : WhetherForTheAgent.everyMessageHereIsForTheAgent,
        // A linked sender is a LID or a phone number, and neither says
        // whether a person or a program sends from it.
        byAPerson: WhetherSaidByAPerson.notKnown,
        key: key,
        node: UserSaid(
          author: sender.actor,
          source: source,
          text: ReceivedText.withBadCharactersReplaced(text),
          quotes: quote,
        ),
      ),
    );
  }

  /// The text [message] shows and its context info, or a null text when it
  /// is not a text message.
  static (String?, e2e.ContextInfo?) _textOf(e2e.Message message) {
    if (message.hasConversation()) return (message.conversation, null);
    if (message.hasExtendedTextMessage()) {
      final extended = message.extendedTextMessage;
      return (
        extended.text,
        extended.hasContextInfo() ? extended.contextInfo : null,
      );
    }
    return (null, null);
  }

  /// Whether a group message is for the agent: it mentions the account, by
  /// its LID or its phone number, or it quotes a message the account sent.
  static WhetherForTheAgent _forTheAgentInAGroup(
    e2e.ContextInfo? context,
    _Account account,
  ) {
    if (context == null) return WhetherForTheAgent.notForTheAgent;
    final mentioned = [
      for (final jid in context.mentionedJID) WhatsAppJid.parse(jid),
    ];
    if (mentioned.any(account.isThisAccount)) {
      return WhetherForTheAgent.mentionsTheAgent;
    }
    if (context.hasStanzaID() &&
        account.isThisAccount(WhatsAppJid.parse(context.participant))) {
      return WhetherForTheAgent.quotesAPostOfTheAgents;
    }
    return WhetherForTheAgent.notForTheAgent;
  }

  static _QuoteRead _quoteOf(e2e.ContextInfo? context) {
    if (context == null || !context.hasStanzaID()) return const _NoQuote();
    final source = SourceMessageId.parse(context.stanzaID);
    if (source == null) return const _QuoteUnreadable();
    final QuotedAuthor author = switch (WhatsAppJid.parse(
      context.participant,
    )) {
      final jid? when jid.server != WhatsAppJidServer.group => KnownAuthor(
        jid.actor,
      ),
      _ => const UnknownAuthor(null),
    };
    final quoted = context.hasQuotedMessage() ? context.quotedMessage : null;
    final preview = switch (quoted) {
      final q? when q.hasConversation() => q.conversation,
      final q? when q.hasExtendedTextMessage() => q.extendedTextMessage.text,
      _ => null,
    };
    return _Quoted(
      Quote(
        source: source,
        author: author,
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
