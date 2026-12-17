/// What a received message said, as the session records it: only the text,
/// whom it mentions and what it quotes. Nothing else of the message is kept,
/// so keys the phone shares with its devices (app state keys, group sender
/// keys, media keys) never reach the logbook.
library;

import 'package:checked_json/checked_json.dart';
import 'package:whatsapp_client/wa_e2e.dart' as e2e;
import 'package:whatsapp_client/whatsapp_client.dart';

import 'linked_delivery.dart' show WireText;

/// What a received message said.
sealed class LinkedContent {
  const LinkedContent();

  /// [content] with WhatsApp's wrappers (disappearing, view-once, edited,
  /// captioned) taken off: a [LinkedText] for a text, else [LinkedNotText].
  factory LinkedContent.of(ReceivedContent content) => switch (content) {
    E2EContent(:final message) => switch (_textOf(_unwrapped(message))) {
      (final text?, final context) => LinkedText._(
        text: text,
        mentions: [
          for (final jid in context?.mentionedJID ?? const <String>[])
            WireText.of(jid),
        ],
        quote: switch (context) {
          final c? when c.hasStanzaID() => LinkedQuote._(
            id: WireText.of(c.stanzaID),
            participant: c.hasParticipant() ? WireText.of(c.participant) : null,
            preview: c.hasQuotedMessage()
                ? _textOf(_unwrapped(c.quotedMessage)).$1
                : null,
          ),
          _ => null,
        },
      ),
      (null, _) => const LinkedNotText(),
    },
    ArmadilloContent() => const LinkedNotText(),
  };

  /// [json] as content, read strictly.
  factory LinkedContent.fromJson(JsonObject json) =>
      switch (LinkedContentKind.parse(json.string('kind'))) {
        LinkedContentKind.text => LinkedText._(
          text: json.string('text'),
          mentions: [
            for (final (i, jid) in json.strings('mentions').indexed)
              WireText.parse(jid) ??
                  (throw JsonFieldException.at(
                    json.path.named('mentions').element(i),
                    const WantedPhrase('an address'),
                  )),
          ],
          quote: switch (json.objectOrNull('quote')) {
            final q? => LinkedQuote._fromJson(q),
            null => null,
          },
        ),
        LinkedContentKind.notText => const LinkedNotText(),
        null => throw JsonFieldException.at(
          json.path.named('kind'),
          const WantedPhrase('text or not-text'),
        ),
      };

  JsonObject toJson();
}

/// The kinds of [LinkedContent], as the envelope names them.
enum LinkedContentKind {
  text('text'),
  notText('not-text');

  const LinkedContentKind(this.wire);

  final String wire;

  static LinkedContentKind? parse(String s) {
    for (final kind in values) {
      if (kind.wire == s) return kind;
    }
    return null;
  }
}

/// A text message: what it said, whom it mentions, what it quotes.
final class LinkedText extends LinkedContent {
  const LinkedText._({
    required this.text,
    required this.mentions,
    required this.quote,
  });

  final String text;

  /// The addresses it @mentions, as WhatsApp gave them.
  final List<WireText> mentions;

  final LinkedQuote? quote;

  @override
  JsonObject toJson() => JsonObject.of({
    'kind': LinkedContentKind.text.wire,
    'text': text,
    'mentions': [for (final m in mentions) m.value],
    'quote': ?quote?._toJson(),
  });
}

/// What a text quotes: the quoted message's id, who wrote it when the
/// message said, and its text when it carried one.
final class LinkedQuote {
  const LinkedQuote._({
    required this.id,
    required this.participant,
    required this.preview,
  });

  factory LinkedQuote._fromJson(JsonObject json) => LinkedQuote._(
    id: _parsed(json.string('id'), json.path.named('id')),
    participant: switch (json.stringOrNull('participant')) {
      final p? => _parsed(p, json.path.named('participant')),
      null => null,
    },
    preview: json.stringOrNull('preview'),
  );

  final WireText id;
  final WireText? participant;
  final String? preview;

  JsonObject _toJson() => JsonObject.of({
    'id': id.value,
    'participant': ?participant?.value,
    'preview': ?preview,
  });
}

/// Anything but a text. What it was is not kept.
final class LinkedNotText extends LinkedContent {
  const LinkedNotText();

  @override
  JsonObject toJson() =>
      JsonObject.of({'kind': LinkedContentKind.notText.wire});
}

WireText _parsed(String s, FieldPath at) =>
    WireText.parse(s) ??
    (throw JsonFieldException.at(at, const WantedPhrase('an address or id')));

/// [message] with its wrappers taken off, as whatsmeow's UnwrapRaw does, at
/// most a few deep.
e2e.Message _unwrapped(e2e.Message message) {
  var m = message;
  for (var depth = 0; depth < 4; depth++) {
    final inner = switch (m) {
      _ when m.hasEphemeralMessage() => m.ephemeralMessage,
      _ when m.hasViewOnceMessage() => m.viewOnceMessage,
      _ when m.hasViewOnceMessageV2() => m.viewOnceMessageV2,
      _ when m.hasViewOnceMessageV2Extension() => m.viewOnceMessageV2Extension,
      _ when m.hasDocumentWithCaptionMessage() => m.documentWithCaptionMessage,
      _ when m.hasEditedMessage() => m.editedMessage,
      _ => null,
    };
    if (inner == null || !inner.hasMessage()) return m;
    m = inner.message;
  }
  return m;
}

/// The text [message] shows and its context info; a null text when it is
/// not a text message.
(String?, e2e.ContextInfo?) _textOf(e2e.Message message) {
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
