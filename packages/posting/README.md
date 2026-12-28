# is_whatsapp_business_posting

How the agent's posts reach people in WhatsApp through Meta's Cloud API,
drawn as data and never sent. Nothing here holds a Meta token or reaches the
network: the flight director checks what is drawn, and the web request
driver signs and sends it.

- `whatsAppCloudShape` is WhatsApp's post shape (is_conversation_vocabulary
  0.17's `PostShape`), the candidate for Nick to sign off into an agency's
  rules. Every request is a POST to
  `https://graph.facebook.com/v27.0/<phone_number_id>/messages` with exactly
  this body:

  ```
  {"messaging_product": "whatsapp", "recipient_type": <pinned>,
   "to": <pinned>, "type": "text",
   "text": {"body": <text>, "preview_url": false}}
  ```

  The text is unescaped (JSON's own escaping is the wire's), at most 4096
  UTF-16 code units and never empty; a post is at most 10 messages. The
  pinned values come from the relay's vouched admission (see
  is_whatsapp_business_vocabulary), never from this program, so it can't aim a post at
  another conversation. A 2xx names the message at `messages[0].id`; a 400,
  401, 403, 404 or 429 means nothing was created. `whatsAppCloudShapeJson(
  linkPreviews: true)` is the variant with link previews on, for an agency
  that wants them.
- `drawWhatsAppPost` answers an approved post: a `DrawnPost` with one body per
  message, or a `RefusedToDraw`, `too-long` past the shape's message limit,
  `unknown-shape` for a shape or endpoint it can't draw for. It only cuts
  the text into pieces; each body is is_conversation_vocabulary's
  `drawFromShape` of one piece, from the shape the request carries, so a
  variant signed off later draws the same: literals as they are, pins from
  the endpoint, the one text slot escaped by its table. It cuts the sources
  the flight director checks against: the text, the shape's footer join (a
  blank line) and the footer as one, so a short footed post is one message;
  under a shape with no footer join, the text and the footer separately. A long text is cut only between
  grapheme clusters, at the last whitespace past halfway when there is one.
- `answerDrawingRequests` answers each of the flight director's WhatsApp
  drawing requests in the logbook, once, naming the request as previous.
  Trouble with one request is logged and passed over, so it never holds up
  the other posts; the flight director denies a post nobody answers. It
  stops only when the sender table won't let it answer, or when an answer
  may or may not be in, which a restart reads back.
- The program `whatsapp-business-post-drawing` runs that loop
  (`answer-requests`), prints the candidate shape (`shape`), and draws one
  post by hand (`draw`, one JSON request on stdin).

## Running it

```
LOGBOOK_READ_SOCKET=<absolute path> LOGBOOK_WRITE_SOCKET=<absolute path> \
  dart run is_whatsapp_business_posting:whatsapp-business-post-drawing answer-requests
```

It exits 78 when starting it again would stop it the same way, and 1 when
the logbook went away and it should be started again. The sender table needs,
beside what it gives the flight director:

```
<this user> answer-to-drawing-request.whatsapp-business
extends: drawing-request.whatsapp-business -
extends: answer-to-drawing-request.whatsapp-business drawing-request.whatsapp-business
reads: <this user> drawing-request.whatsapp-business answer-to-drawing-request.whatsapp-business
```

`dart run tool/mutate.dart` breaks each of the loop's safeguards in turn and
checks that a test fails.

It is part of
[whatsapp_business_connector](https://github.com/intersyntactic/whatsapp_business_connector),
not published.
