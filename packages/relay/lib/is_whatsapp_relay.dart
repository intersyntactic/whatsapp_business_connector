/// WhatsApp's relay for Meta's Cloud API: the check an is_relay [RelayServer]
/// runs on each webhook POST, the sign-up handshake the relay program
/// answers in front of it, the parse of a POST's bytes, and
/// [WhatsAppEventTranslator], which says what each message in a recorded POST
/// is.
library;

import 'package:is_relay/is_relay.dart' show RelayServer;

export 'src/meta_secrets.dart';
export 'src/whatsapp_delivery.dart';
export 'src/whatsapp_delivery_check.dart';
export 'src/whatsapp_event_translator.dart';
export 'src/whatsapp_ids.dart';
