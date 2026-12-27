/// WhatsApp's Cloud API post shape, as data: the candidate for Nick to sign
/// off into an agency's rules. Nothing reads it from here at run time; the
/// flight director reads the signed-off copy in the rules.
library;

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostShape;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show
        CreationReadingRule,
        JsonFieldName,
        JsonIndex,
        JsonKey,
        JsonPath,
        RefusingStatus;
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show WhatsAppPin, whatsAppPlatformName;

/// The Graph API version every post names. Moving it means moving the web
/// request driver's sign-in, which is pinned to the same path.
const graphVersion = 'v27.0';

/// The longest text one message carries, in UTF-16 code units: Meta's limit
/// on a text message's body, safe whichever unit Meta counts, since a code
/// point or a character is never fewer code units than one.
const whatsAppMaxText = 4096;

/// The most messages one post becomes.
const whatsAppMaxMessages = 10;

/// The driver that sends a WhatsApp Cloud post: the web request driver,
/// which makes each body one HTTPS POST to Meta.
const whatsAppPostDriver = 'web-driver';

/// What joins a post's text and its footer in one message: a blank line.
const whatsAppFooterJoin = '\n\n';

/// The shape's JSON, as a signed-off rules file holds it: a POST to
/// `https://graph.facebook.com/v27.0/<phone_number_id>/messages` whose body
/// is exactly
///
///     {"messaging_product": "whatsapp", "recipient_type": <pinned>,
///      "to": <pinned>, "type": "text",
///      "text": {"body": <text>, "preview_url": false}}
///
/// with the text unescaped (JSON's own escaping is the wire's), at most
/// [whatsAppMaxText] code units and never empty, and link previews off. A
/// footed post's text and footer may share a body, joined by
/// [whatsAppFooterJoin]. A 2xx names the message at `messages[0].id`.
Map<String, Object?> whatsAppCloudShapeJson({bool linkPreviews = false}) => {
  'platform': whatsAppPlatformName,
  'driver': whatsAppPostDriver,
  'escapeTables': {'none': <String, Object?>{}},
  'templates': {
    'message': {
      'object': {
        'messaging_product': {'literal': 'whatsapp'},
        'recipient_type': {'pinned': WhatsAppPin.recipientType.wire},
        'to': {'pinned': WhatsAppPin.to.wire},
        'type': {'literal': 'text'},
        'text': {
          'object': {
            'body': {
              'text': {
                'escape': 'none',
                'maxLength': whatsAppMaxText,
                'nonEmpty': true,
                'source': 'post',
              },
            },
            'preview_url': {'literal': linkPreviews},
          },
        },
      },
    },
  },
  'body': 'message',
  'maxRequestsPerPost': whatsAppMaxMessages,
  'webRequests': {
    'address': {
      'base': {'literal': 'https://graph.facebook.com/'},
      'segments': [
        {'literal': graphVersion},
        {'pinned': WhatsAppPin.phoneNumberId.wire},
        {'literal': 'messages'},
      ],
    },
    'response': _readingRule.toJson(),
  },
  'footerJoin': whatsAppFooterJoin,
};

/// The candidate shape, link previews off.
final whatsAppCloudShape = PostShape.fromJson(
  JsonValue.parse(whatsAppCloudShapeJson()),
);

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
