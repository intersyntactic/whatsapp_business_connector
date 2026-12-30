# Changelog

is_whatsapp_business_posting is tagged `is_whatsapp_business_posting-vX.Y.Z` (annotated) on
main and not published.

## 0.1.0

- `WhatsAppLayout`: WhatsApp's Cloud API layouts as data for sign-off, `post`,
  `post-with-link-previews` and `notice`, each limited to the numbers an
  agency posts from (`NumbersToPostFrom`).
- `whatsAppRoutingFields` and `routingFieldsOpenedBy`: the fields that route a
  message, and which of them a shape opens to a connector's contents.
- `drawWhatsAppPost`: an agent's post as the text of each message, at most ten
  of at most 4096 UTF-16 code units, or a refusal.
- `answerDrawingRequests`: answers each `drawing-request.whatsapp-business`
  in the logbook under `answer-to-drawing-request.whatsapp-business`, once.
  Trouble with one request never holds up the others.
- The `whatsapp-business-post-drawing` program: `answer-requests` runs that
  loop, and `shape` prints a layout for the numbers given.
