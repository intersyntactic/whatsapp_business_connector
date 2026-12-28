# Changelog

is_whatsapp_business_posting is tagged `is_whatsapp_business_posting-vX.Y.Z` (annotated) on
main and not published.

## 0.1.0

- `whatsAppCloudShape` and `whatsAppCloudShapeJson`: WhatsApp's Cloud API post
  shape as data (is_conversation_vocabulary 0.17), for sign-off. The text sits
  in the nested `text.body` slot, at most 4096 UTF-16 code units and never
  empty; `preview_url` is the literal `false` (`true` in the link-previews
  variant); `recipient_type` and `to` are pinned; at most 10 messages a post;
  `messages[0].id` read as the message, with a 400, 401, 403, 404 or 429 as
  nothing created; `footerJoin` a blank line (`whatsAppFooterJoin`). Its
  `driver` is `web-driver` (`whatsAppPostDriver`), the web request driver
  both agencies' sender tables name; its address, on the fixed base
  `https://graph.facebook.com/`, and its response rule sit under
  `webRequests`; its one text slot has `source` `post`.
- `drawWhatsAppPost`: an approved post drawn into a `DrawnPost`, generically
  from the shape the request carries, or a `RefusedToDraw` (`too-long`,
  `unknown-shape`). This program only cuts the text into pieces; each body
  is is_conversation_vocabulary's `drawFromShape` of one piece, so no
  `switch` over the shape's body nodes is ours to keep up. It refuses a
  shape whose posts aren't web requests, and the slot's
  table and length come from `PostShape.textSlots`. Under a shape with a
  footer join, the text, the join and the footer are cut as one, so a short
  footed post is one message; otherwise the footer is messages of its own.
- `answerDrawingRequests`: answers each `drawing-request.whatsapp-business`
  in the logbook under `answer-to-drawing-request.whatsapp-business`, once.
  Trouble with one request never holds up the others.
- The `whatsapp-business-post-drawing` program: `answer-requests` runs that
  loop, `shape` prints the candidate shape, `draw` answers one post given on
  stdin.
