/// The agent's posts to WhatsApp through Meta's Cloud API, laid out as data:
/// [answerDrawingRequests] reads the flight director's requests from the
/// logbook and writes back what [drawWhatsAppPost] answers, the text of each
/// message or a refusal. [WhatsAppLayout] is every layout there is to sign
/// off, a post's and a notice's; the flight director writes the messages from
/// the signed copy. Nothing here sends or holds a token.
library;

export 'src/answer_drawing_requests.dart';
export 'src/whatsapp_layouts.dart';
export 'src/whatsapp_post_drawing.dart';
export 'src/whatsapp_routing_fields.dart';
