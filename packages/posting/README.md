# is_whatsapp_business_posting

How the agent's posts reach people in WhatsApp through Meta's Cloud API, laid
out as data and never sent. Nothing here holds a Meta token or reaches the
network: the flight director writes each message from the layout Nick signed
and the texts this package gives it, and the web request driver sends it.

- `WhatsAppLayout` is every layout there is, each an is_conversation_vocabulary
  `PostShape` for Nick to sign off into an agency's rules:

  | Name | What |
  |---|---|
  | `post` | An agent's post, link previews off, at most 10 messages |
  | `post-with-link-previews` | The same, with a preview of each message's first link, which Meta fetches |
  | `notice` | The flight director's sentence that something was refused |

  Every message is a POST to
  `https://graph.facebook.com/v27.0/<phone_number_id>/messages` with exactly
  this body:

  ```
  {"messaging_product": "whatsapp", "recipient_type": <pinned>,
   "to": <pinned>, "type": "text",
   "text": {"body": <text>, "preview_url": false}}
  ```

  The pinned values come from the conversation, as the relay read it from a
  delivery whose signature it checked (see is_whatsapp_business_vocabulary).
  A 2xx names the message at `messages[0].id`; a 400, 401, 403, 404 or 429
  means nothing was created.
- **A layout is limited to the agency's numbers.** One Meta token can post
  from every number on its account, so `shapeFor` takes the numbers an agency
  posts from (`NumbersToPostFrom`), and the flight director grants no message
  from another. No number is in this package's code. Adding one makes a new
  layout to sign.
- **A post has one place, the text.** `whatsAppRoutingFields` lists every
  field of Meta's that says where a message goes, who sees it, who it is from
  or what kind it is, and `routingFieldsOpenedBy` says which of them a shape
  makes a place of. A test holds every layout to none.
- **Nothing checks the text.** It is sent as the agent wrote it, WhatsApp's
  formatting characters included.
- **A notice looks like any other message.** WhatsApp has no plain message
  with a look of its own, so an agent could write the same words in a post.
  The sentence's formatting characters become look-alikes that do nothing,
  since WhatsApp has no way to escape them. It says nothing on how to start
  again.
- `WhatsAppLayout.of` says which layout a shape is, whatever numbers it is
  limited to, so a test can hold an agency's rules file to the layouts here.
- `drawWhatsAppPost` answers a request: the text for each message, or a
  refusal, `TooManyMessages` past ten and `UnknownShape` for a shape that is
  no post layout of this package's. The text, a blank line and the footer are
  cut as one, so a short footed post is one message. A message is at most 4096
  UTF-16 code units. A long text is cut only between grapheme clusters, at the
  last whitespace past halfway when there is one.
- `answerDrawingRequests` answers each of the flight director's WhatsApp
  drawing requests in the logbook, once, naming the request as previous.
  Trouble with one request is logged and passed over, so it never holds up
  the other posts; the flight director denies a post nobody answers. It
  stops only when the sender table won't let it answer, or when an answer
  may or may not be in, which a restart reads back.
- The program `whatsapp-business-post-drawing` runs that loop
  (`answer-requests`) and prints a layout for sign-off
  (`shape <layout> <phone_number_id>...`).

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

`dart run tool/mutate.dart` breaks each safeguard in turn and checks that a
test fails.

It is part of
[whatsapp_business_connector](https://github.com/intersyntactic/whatsapp_business_connector),
not published.
