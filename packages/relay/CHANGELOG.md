# Changelog

From 0.10.0 this is is_whatsapp_business_relay, tagged
`is_whatsapp_business_relay-vX.Y.Z` (annotated) on main and not published:
infra builds it from the tag. 0.9.0 was tagged `is_whatsapp_relay-v0.9.0`.

## 0.11.0

- Each message now names where a post to its conversation goes: a
  `PostEndpoint` of platform `whatsapp-business` (is_conversation_vocabulary 0.17),
  pinning `phone_number_id` (the business number it came to),
  `recipient_type` and `to`: a group's id for a group, the sender's phone
  number, Meta's `from`, for a one-to-one chat. Every value comes from a
  delivery whose signature was checked, never from the posting program. A
  sender with no digits-only phone number (a username user, or anything
  malformed in `from`) has no endpoint, so a post there is refused; a user
  id is never a recipient.
- `PhoneNumberId`, `GroupId` and `WhatsAppPhoneNumber` are
  is_whatsapp_business_vocabulary's, and no longer exported from here:
  import that package for them. The relay no longer depends on the posting
  program. `InboundMessage.fromPhone` is new.
- The platform is named `whatsapp-business` on the wire, where it was
  `whatsapp`: the entry kind is `whatsapp-business-event`, and addresses
  and actor ids start `whatsapp-business:` (`whatsapp-business:group:…`,
  `whatsapp-business:user:…`). The source, the addresses, the actor ids and
  the endpoints all spell it with is_whatsapp_business_vocabulary's
  `whatsAppPlatformName`. The logbook's sender table must let the relay's
  user send `whatsapp-business-event`.
- On is_relay 0.25.0 and is_relayed_event_vocabulary 0.13.0 (r5): a POST
  is recorded as one `whatsapp-business-event` entry per message, holding
  the translated event and the sha256 of the POST, with no head, no time
  received and no copy of the POST. A status, or a POST with nothing to
  admit, writes none. A redelivered POST writes the very same entries.
- The POST's bytes go to a raw store instead, kept 30 days:
  `whatsAppRelayServer` takes `rawDeliveries`, and the program opens
  `RawDeliveriesInDayFolders.openFromEnvironment` at the new, required
  `RAW_DELIVERIES_ROOT`: an absolute path to a folder used for nothing else
  (one holding anything but day folders is refused), only the relay's user
  may open (0700), outside the logbook and
  its backups. A copy that can't be kept is logged and never refuses the
  POST. A message that can't be read writes no entry and is logged as
  `UNREADABLE`, with the sha256 its POST is kept under.
- `whatsAppEventSource` is `RelayedEventSource.of(whatsAppPlatform)`. Tests
  check, with the vocabulary's `compareEventIdentities`, that a message's
  address and key are the same however it arrives: translated twice, alone,
  batched with others, or after a status.

## 0.10.2

- A signed POST whose text holds a noncharacter (`\uFFFF`) or a lone
  surrogate, written plainly or as a `\u` escape, is recorded, with U+FFFD
  in that character's place in what the translator says. Before, the whole
  POST was refused with 400, so that message and any Meta sent with it was
  never recorded while Meta retried. The recorded bytes are still Meta's,
  untouched; everything else checked_json refuses is still refused.

## 0.10.1

- Each sign-up handshake (Meta's `GET`) writes one line to stderr, the
  journal: `whatsapp relay: handshake 200` or `handshake 403`, or
  `handshake dropped` when too many are in flight. The line holds the
  status only, never the token or the challenge, so a failed verify shows
  up without leaking either.

## 0.10.0

- Renamed from is_whatsapp_relay to is_whatsapp_business_relay, in the
  repo renamed from whatsapp_connector to whatsapp_business_connector: it
  serves Meta's WhatsApp Business Platform (the Cloud API). The program is
  now `whatsapp-business-relay`.
- The number check is an allowlist: a POST is recorded only when every
  change in it names this relay's phone number id in
  `value.metadata.phone_number_id`. A group change, an unknown field, a
  change whose number is missing or not a string, or an entry whose
  changes can't be read now refuses the POST (403, with an alarm), where
  before it was left out of the check and the POST recorded. A body with
  no changes is refused (400). So the relay must sit only behind one
  number's `override_callback_uri`: account-level fields Meta sends without
  metadata (account_update, template and quality updates) belong to the
  app's callback, and one arriving here, even beside a real message,
  refuses the whole POST.

## 0.9.0

- Renamed from is_whatsapp_connector to is_whatsapp_relay, now the relay
  member of the whatsapp_connector workspace, built on is_relay 0.23's
  `RelayServer` (is_relayed_event_vocabulary 0.12, is_conversation_vocabulary
  0.14, is_node_vocabulary 0.1).
- One logbook entry per webhook POST, Meta's bytes untouched, with one
  translation per item in its head. `WhatsAppDelivery.oneItemBodies` is gone.
- The translator runs in the relay and reads one POST alone: a reply's quoted
  author is now always unknown. `WhatsAppMessageAuthors` is gone.
- No replay cache: a repeat is recorded again and the docking station decides
  each message once by its key.
- A POST for another business number is refused with 403 and an `alarm:`
  log line, where it was answered 200 and dropped.
- Bodies up to 4 MiB, above Meta's 3 MB.
- The posting half (`whatsapp_requests.dart`) and the linked-device route are
  taken out until they are rebuilt; they can be read at
  `is_whatsapp_connector-v0.8.0`.

Before 0.9.0 each version was tagged `is_whatsapp_connector-vX.Y.Z` (annotated) on main.
Earlier names: is_whatsapp_module up to 0.6.0, tagged
`is_whatsapp_module-vX.Y.Z`, and is_whatsapp_conversation_connector at 0.7.0,
tagged `is_whatsapp_conversation_connector-v0.7.0`. From 0.0.7 each is also
published on pub.dev; earlier versions are tags only, pinned by git.

## 0.8.0

- Renamed from is_whatsapp_conversation_connector to is_whatsapp_connector:
  a connector is named for its platform alone. The library is now
  `package:is_whatsapp_connector/is_whatsapp_connector.dart`.
  Nothing else changes.

## 0.7.0

- Renamed from is_whatsapp_module to is_whatsapp_conversation_connector.
  The library is now
  `package:is_whatsapp_conversation_connector/is_whatsapp_conversation_connector.dart`.
  Nothing else changes.

## 0.6.0

- Moves to is_docking_station_api ^0.28.0. Each `MessageSaid` now says
  whether a person said it. Both translators say `notKnown`: neither Meta's
  webhook nor a linked sender carries a flag for a bot.

## 0.5.0

- Moves to is_docking_station_api ^0.27.0, where translators run inside the
  docking station and the separate-process answer types are gone. Neither
  translator used them.
- Breaking: `InboundMessage.fromPhone` is gone. Nothing read it, and
  `from_user_id` names the sender.
- A reply whose quoted `context.id` is not a message id is now unreadable,
  not a message quoting nothing, as a malformed `group_id` already was.
- Breaking: `recordEvent` and `connectToUnixSocket` take a `UnixSocketPath`
  (absolute, no NUL, fits `sun_path`) instead of a `String`. The relay
  refuses to start on a `LOGBOOK_SOCKET` that isn't one.

## 0.4.0

- Moves to is_airlock_api ^0.39.0, which replaces 0.38.0 in the checked_json
  0.6 window. A reply writer that throws while drawing, such as
  `LinkedReplyContent`, is now recorded as a `ReplyDoesNotFitEndpoint` deny
  instead of a throw out of `decided`.

## 0.3.0

- Moves to is_docking_station_api ^0.26.0, is_airlock_api ^0.38.0,
  is_conversation_vocabulary ^0.9.0 and is_content_id ^0.2.1 (dev), the
  checked_json 0.6 window's pins.
- Breaking: both translators' `step` returns a `StepTaken`.
  `EventTranslated` carries what it returned before.
- A body that can't be read is now `EventUnreadable`, not `NothingToAdmit`,
  so the station decides it unreadable and logs it instead of dropping it
  silently. That covers a linked entry that doesn't parse, a Cloud body
  that isn't a webhook, and a text message whose id, group id or author
  doesn't parse. Statuses, other message types and the account's own
  messages are still `NothingToAdmit`.
- New: `MessagesChange.leftOutAMessage` and
  `WhatsAppDelivery.leftOutAMessage`, which say whether a `messages` change
  held a message the parser couldn't read and left out.

## 0.2.0

- Moves to is_airlock_api ^0.37.0. `WritesReplyContentForDriver`, the one
  name taken from it, is unchanged; nothing here used `WaitingToStart` or
  asserted a refusal's text.
- Locks is_logbook_format 0.5.2 (dev), for the checked_json 0.6 window.

## 0.1.0

- Moves to checked_json ^0.6.0, is_shapes ^0.8.0, is_airlock_api ^0.36.0,
  is_docking_station_api ^0.24.0, is_conversation_vocabulary ^0.8.0,
  is_relayed_event_vocabulary ^0.6.0, is_web_request_vocabulary ^0.7.0 and
  is_web_address_vocabulary ^0.3.0. No public name here changes.
- A linked entry's fields are read with checked_json's `parsed` and
  `parsedOrNull`, so a refusal names the field's path and never its value.

## 0.0.9

- Moves to is_airlock_api ^0.34.0, is_conversation_vocabulary ^0.6.0,
  is_docking_station_api ^0.23.0, is_relayed_event_vocabulary ^0.4.0,
  is_sign_in_vocabulary ^0.1.4 and is_logbook_format ^0.5.0 (dev).
  `WritesReplyContentForDriver`, the one name taken from is_airlock_api, is
  unchanged.
- The Cloud route still hands out no reply endpoint: WhatsApp nests its
  text at `text.body`, which conversation vocabulary 0.6's pinned body
  can't express. The route waits for its writer's own body shape.

## 0.0.8

- Moves to is_docking_station_api ^0.21.0, is_airlock_api ^0.31.0,
  is_conversation_vocabulary ^0.5.1, is_web_request_vocabulary ^0.5.0,
  is_web_address_vocabulary ^0.2.0 and is_logbook_format ^0.3.0 (dev).
  Takes is_relayed_event_vocabulary ^0.2.0 directly, where
  `RelayedEventSource` and `encodeRelayedEvent` now live.
- Removes `whatsappReplyEndpoint`, and a Cloud message is said with no
  reply endpoint. WhatsApp's message body nests its text, which no reply
  endpoint in is_conversation_vocabulary 0.5 can express, so the Cloud
  route has no replies until its writer has its own body shape.
- `Recorded` carries no entry hash; nothing read it.
- `recordEvent` takes the function it connects with (default
  `connectToUnixSocket`), and writes only on a connection made within its
  deadline; one that lands after it is closed unwritten.
- `whatsappTextRequest` is a `ProposedRequest.change` whose body carries
  its content type, `application/json` (was a
  `content-type: application/json; charset=utf-8` header).
- The Cloud relay answers a body over its cap that has no declared
  length, instead of crashing the handler and leaving the sender with no
  answer.
- The README checks the Cloud relay against is_relay's "What a source
  must supply" list, with one issue per gap.

## 0.0.7

- Owns the linked entry types (`LinkedEntry`, `LinkedChat`, `LinkedSender`
  and the rest) that read and write `whatsapp-linked-event` entries,
  copied unchanged from is_whatsapp_linked_device_api 0.4.2, which this
  package replaces. The main library exports them as that package did. No
  wire change.
- First version published on pub.dev.
- The README warns that the linked-device route uses an unofficial client
  and can get a WhatsApp account banned.

## 0.0.6

- On the checked_json 0.5 / is_shapes 0.7 line: is_docking_station_api
  ^0.18.0, is_airlock_api ^0.29.0, is_conversation_vocabulary ^0.3.3 and
  is_web_address_vocabulary ^0.1.4.
- A malformed group id refuses its message instead of reading as a
  private chat; an out-of-range timestamp reads as no time instead of
  throwing.

## 0.0.5

- Moves to is_docking_station_api ^0.15.0. No code change.

## 0.0.4

- Moves to is_airlock_api ^0.28.0. No code change.

## 0.0.3

- The linked translator names `RepliesThroughDriverToAddress` (the chat's
  address) as each message's reply endpoint.
- `WhatsAppText.split` cuts only between grapheme clusters.

## 0.0.2

- First tagged version.
