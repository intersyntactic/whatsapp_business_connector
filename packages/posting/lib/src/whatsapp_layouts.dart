/// WhatsApp's Cloud API layouts, as data: each a [PostShape] for Nick to sign
/// off into an agency's rules. Nothing reads one from here to send with; the
/// flight director reads the signed-off copy in the rules.
library;

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PinnedSegment, PlaceName, PostAsWebRequests, PostShape;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show
        CreationReadingRule,
        JsonFieldName,
        JsonIndex,
        JsonKey,
        JsonPath,
        RefusingStatus;
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show PhoneNumberId, WhatsAppPin, whatsAppPlatformName;

/// The Graph API version every post names. Moving it means moving the web
/// request driver's sign-in, which is pinned to the same path.
const graphVersion = 'v27.0';

/// The longest text one message carries, in UTF-16 code units: Meta's limit
/// on a text message's body, safe whichever unit Meta counts, since a code
/// point or a character is never fewer code units than one.
const whatsAppMaxText = 4096;

/// The most messages one post becomes.
const whatsAppMaxMessages = 10;

/// The driver that sends a WhatsApp Cloud message: the web request driver,
/// which makes each body one HTTPS POST to Meta.
const whatsAppPostDriver = 'web-driver';

/// The one place in a post's layouts: a message's text.
final whatsAppTextPlace = PlaceName.parse('text')!; // fits a place's alphabet

/// The business numbers an agency posts from, by Meta's id for each. One Meta
/// token can post from every number on its account, so each layout is limited
/// to these.
final class NumbersToPostFrom {
  NumbersToPostFrom._(Iterable<PhoneNumberId> ids)
    : ids = List.unmodifiable(ids);

  /// Null when [ids] is empty or repeats one.
  static NumbersToPostFrom? of(List<PhoneNumberId> ids) =>
      ids.isEmpty || ids.toSet().length != ids.length
      ? null
      : NumbersToPostFrom._(ids);

  /// Never empty. Their order is part of a layout's id.
  final List<PhoneNumberId> ids;
}

/// Every layout this connector has.
enum WhatsAppLayout {
  /// An agent's post, link previews off.
  post('post'),

  /// An agent's post, with a preview of the first link in each message. Meta
  /// fetches that link.
  postWithLinkPreviews('post-with-link-previews'),

  /// The flight director's sentence that something was refused.
  notice('notice');

  const WhatsAppLayout(this.stableName);

  /// The name whoever checks an agency's rules asks for this layout by.
  final String stableName;

  /// The layout named [name]; null when there is none.
  static WhatsAppLayout? named(String name) {
    for (final layout in values) {
      if (layout.stableName == name) return layout;
    }
    return null;
  }

  /// Which layout [shape] is, whatever numbers it is limited to; null when it
  /// is none of them, or takes any number.
  static WhatsAppLayout? of(PostShape shape) {
    final numbers = _numbersOf(shape);
    if (numbers == null) return null;
    for (final layout in values) {
      if (layout.shapeFor(numbers) == shape) return layout;
    }
    return null;
  }

  /// This layout, as an agency that posts from [numbers] signs it.
  PostShape shapeFor(NumbersToPostFrom numbers) => PostShape.fromJson(
    JsonValue.parse(<String, Object?>{
      'platform': whatsAppPlatformName,
      'driver': whatsAppPostDriver,
      'webRequests': {
        'address': {
          'base': {'literal': 'https://graph.facebook.com/'},
          'segments': [
            {'literal': graphVersion},
            {
              'pinned': WhatsAppPin.phoneNumberId.wire,
              'oneOf': [for (final id in numbers.ids) id.value],
            },
            {'literal': 'messages'},
          ],
        },
        'response': _readingRule.toJson(),
      },
      ...switch (this) {
        WhatsAppLayout.post => _post(linkPreviews: false),
        WhatsAppLayout.postWithLinkPreviews => _post(linkPreviews: true),
        WhatsAppLayout.notice => {
          'notice': {
            'body': _textMessage({
              'sentence': {'escape': _noMarkdown, 'maxLength': whatsAppMaxText},
            }, linkPreviews: false),
          },
        },
      },
    }),
  );
}

Map<String, Object?> _post({required bool linkPreviews}) => {
  'post': {
    'body': _textMessage({
      'place': {
        'name': whatsAppTextPlace.value,
        'takes': 'text',
        'mayBeLeftOut': false,
      },
    }, linkPreviews: linkPreviews),
    'maxRequestsPerPost': whatsAppMaxMessages,
  },
};

/// A text message whose body is [text], as a layout's JSON writes it:
///
///     {"messaging_product": "whatsapp", "recipient_type": <pinned>,
///      "to": <pinned>, "type": "text",
///      "text": {"body": <text>, "preview_url": <linkPreviews>}}
Map<String, Object?> _textMessage(
  Map<String, Object?> text, {
  required bool linkPreviews,
}) => {
  'object': {
    'messaging_product': {'fixed': 'whatsapp'},
    'recipient_type': {'pinned': WhatsAppPin.recipientType.wire},
    'to': {'pinned': WhatsAppPin.to.wire},
    'type': {'fixed': 'text'},
    'text': {
      'object': {
        'body': text,
        'preview_url': {'fixed': linkPreviews},
      },
    },
  },
};

/// The characters WhatsApp reads as formatting, each as one that looks like
/// it and does nothing. WhatsApp has no way to escape them.
const _noMarkdown = {
  '*': '\u2217', // ∗ asterisk operator
  '_': '\uFF3F', // ＿ fullwidth low line
  '~': '\u223C', // ∼ tilde operator
  '`': '\u02CB', // ˋ modifier letter grave accent
  '>': '\u203A', // › single right-pointing angle quotation mark
};

/// The numbers [shape]'s address is limited to; null when it has no such
/// limit, or one that isn't of Meta's ids.
NumbersToPostFrom? _numbersOf(PostShape shape) {
  if (shape.delivery case PostAsWebRequests(:final address)) {
    for (final segment in address.segments) {
      if (segment case PinnedSegment(:final oneOf?)) {
        final ids = [for (final id in oneOf) ?PhoneNumberId.parse(id)];
        return ids.length == oneOf.length ? NumbersToPostFrom.of(ids) : null;
      }
    }
  }
  return null;
}

/// A 2xx names the message it posted at `messages[0].id`. Meta answers a
/// request it refused, and sent nothing for, with a 4xx; [_refusing] are the
/// ones it answers synchronously having created nothing. A 5xx, a dropped
/// connection, a proxy's 408 or a 2xx with no id may have posted. A 2xx is
/// Meta accepting the message, not delivering it: outside the 24-hour window
/// it fails later, by webhook.
final _readingRule = CreationReadingRule.of(
  refusingStatuses: _refusing,
  createdAt: JsonPath([
    JsonKey(JsonFieldName.parse('messages')!),
    JsonIndex.of(0)!,
    JsonKey(JsonFieldName.parse('id')!),
  ]),
)!; // the path ends in a key, so one JsonFieldsToKeep holds it

/// Bad request (including Meta's rate limits, which it answers with a 400
/// and code 130429), unauthorised, forbidden, not found, and too many
/// requests.
final _refusing = [
  for (final code in const [400, 401, 403, 404, 429])
    RefusingStatus.parse(code)!,
];
