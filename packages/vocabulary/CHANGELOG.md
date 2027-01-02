## 0.1.0

- `PhoneNumberId`, `GroupId` and `WhatsAppPhoneNumber` (7 to 15 digits), moved here from
  is_whatsapp_business_posting so the relay no longer depends on the posting program.
- `WhatsAppPin`, the names a WhatsApp Cloud post endpoint pins, and
  `whatsAppPostEndpoint`, the endpoint the relay records for a conversation.
- `whatsAppPlatformName` and `whatsAppPlatform`: the one spelling of the
  platform name `whatsapp-business` (a `PlatformName`, is_conversation_vocabulary
  0.17), which the relay's addresses and endpoints and every WhatsApp post
  shape use.
