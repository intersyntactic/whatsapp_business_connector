/// The agent's posts to WhatsApp through Meta's Cloud API, laid out as data:
/// [drawWhatsAppPost] answers the flight director's request to draw a post
/// with the text of each message, or a refusal. [WhatsAppLayout] is every layout there is to sign
/// off, a post's and a notice's; the flight director writes the messages from
/// the signed copy. Nothing here sends or holds a token.
library;

export 'src/whatsapp_layouts.dart';
export 'src/whatsapp_post_drawing.dart';
export 'src/whatsapp_routing_fields.dart';
