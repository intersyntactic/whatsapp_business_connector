/// WhatsApp's linked-device session: a linked device logged in with
/// whatsapp_client, recording each message it receives in the logbook with
/// what it means. It receives only; it never sends.
library;

export 'src/lid_pairs.dart';
export 'src/linked_content.dart';
export 'src/linked_delivery.dart';
export 'src/linked_event_translator.dart';
export 'src/linked_jid.dart';
export 'src/record_received.dart';
