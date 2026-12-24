/// The name WhatsApp's Cloud API connector goes by as a platform.
library;

import 'package:is_conversation_vocabulary/post_endpoint.dart'
    show PlatformName;

/// The platform name the relay writes in each address and endpoint, and
/// each WhatsApp post shape declares.
const whatsAppPlatformName = 'whatsapp-business';

/// [whatsAppPlatformName] as a [PlatformName].
final whatsAppPlatform = PlatformName.parse(whatsAppPlatformName)!;
