# Changelog

is_whatsapp_business_posting is tagged `is_whatsapp_business_posting-vX.Y.Z` (annotated) on
main and not published.

## 0.1.0

- `whatsAppCloudShape` and `whatsAppCloudShapeJson`: WhatsApp's Cloud API post
  shape as data (is_conversation_vocabulary 0.16), for sign-off. The text sits
  in the nested `text.body` slot, at most 4096 UTF-16 code units and never
  empty; `preview_url` is the literal `false` (`true` in the link-previews
  variant); `recipient_type` and `to` are pinned; at most 10 messages a post;
  `messages[0].id` read as the message, with a 400, 401, 403, 404 or 429 as
  nothing created.
- `drawWhatsAppPost`: a granted post drawn into a `DrawnPost`, generically
  from the shape the grant carries, or a `RefusedToDraw` (`too-long`,
  `unknown-shape`). This program only cuts the text into pieces; each body
  is is_conversation_vocabulary's `drawFromShape` of one piece, so no
  `switch` over the shape's body nodes is ours to keep up. The footer is
  always a message of its own.
- The `whatsapp-business-post-drawing` program: `shape` prints the candidate shape,
  `draw` answers one post given on stdin.
- Not yet: reading grants from the logbook, which waits on the flight
  director's allow entry wire form.
