/// The agent's posts to WhatsApp through Meta's Cloud API, drawn as data for
/// the flight director to check: [answerDrawingRequests] reads its requests
/// from the logbook and writes back what [drawWhatsAppPost] answers, the body
/// of each request to Meta or a refusal, and [whatsAppCloudShape] is
/// the shape those bodies fit, the candidate for sign-off. Nothing here
/// sends or holds a token.
library;

export 'src/answer_drawing_requests.dart';
export 'src/whatsapp_cloud_shape.dart';
export 'src/whatsapp_post_drawing.dart';
