/// What WhatsApp's Cloud API relay and its posting program must agree on:
/// the ids a post is addressed by ([PhoneNumberId], [GroupId],
/// [WhatsAppPhoneNumber]), and [whatsAppPostEndpoint], the values a
/// conversation's posts pin under each [WhatsAppPin].
library;

export 'src/whatsapp_ids.dart';
export 'src/whatsapp_platform.dart';
export 'src/whatsapp_post_endpoint.dart';
