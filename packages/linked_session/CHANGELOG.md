# Changelog

Tagged `is_whatsapp_linked_session-vX.Y.Z` (annotated) on main and not
published: infra builds it from the tag.

## 0.1.0

- A linked device logged in with whatsapp_client, recording each message it
  receives as one `whatsapp-linked-event` entry before it is acknowledged,
  and `LinkedEventTranslator` saying what each one is. Receives only.
- Built on whatsapp_client v0.1.3. A message that names someone by phone
  number with no LID pair known asks WhatsApp for the LID first
  (`lidsLookedUpWith`, bounded by `lidLookupTimeout`, 5 s); a failed, empty
  or late lookup records it under the phone number.
