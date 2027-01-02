# is_whatsapp_business_vocabulary

What WhatsApp's Cloud API relay (`is_whatsapp_business_relay`) and its posting program
(`is_whatsapp_business_posting`) must agree on:

- the ids a post is addressed by, each read once into a type only a valid
  value can be: `PhoneNumberId`, `GroupId`, and `WhatsAppPhoneNumber`, which
  is digits only, because Meta strips every non-digit from `to` and sends to
  what is left;
- `WhatsAppPin`, the names a WhatsApp post endpoint pins its values under
  (`phone_number_id`, `recipient_type`, `to`), which every WhatsApp post
  shape must use;
- `whatsAppPostEndpoint`, the endpoint the relay records for a conversation.

Not published: the workspace's members take it by path.
