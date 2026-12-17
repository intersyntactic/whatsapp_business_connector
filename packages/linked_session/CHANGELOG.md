# Changelog

Tagged `is_whatsapp_linked_session-vX.Y.Z` (annotated) on main and not
published: infra builds it from the tag.

## 0.1.0

- A linked device logged in with whatsapp_client, recording each message it
  receives as one `whatsapp-linked-event` entry before it is acknowledged,
  and `LinkedEventTranslator` saying what each one is. Receives only.
