# is_whatsapp_business_relay

WhatsApp's relay for Meta's Cloud API, built on
[is_relay](https://pub.dev/packages/is_relay)'s `RelayServer`: it checks each
webhook POST, records one logbook entry for each message in it, and only
then answers Meta.

```
Meta ──POST (X-Hub-Signature-256)──▶ RelayServer ──one entry per message──▶ logbook
                                                 ──the POST's bytes──────▶ raw store (30 days)
     ──GET  (hub.* handshake)──────▶ answered in front of it
```

- **One entry per message; Meta's bytes kept apart.** One POST can carry
  several messages and statuses. Each message is one
  `whatsapp-business-event` entry holding what it is and the sha256 of the
  POST it came in. A status, or anything else with nothing to admit, writes
  none. The POST's bytes, untouched, go to the raw store under that sha256
  for 30 days, outside the logbook, so a translation can be checked against
  what Meta sent by translating it again.
- **The signature proves the app, not the number.** One Meta app serves every
  number on the business account, so after the HMAC check every `messages`
  change must be for `WHATSAPP_PHONE_NUMBER_ID`. A POST for another number is
  refused with 403 and logged as an `alarm:` line: only a callback set wrongly
  sends one.
- **No replay cache.** Meta's signature carries no time, so a captured POST
  stays validly signed. An entry holds no clock and nothing but what the POST
  says, so a repeat writes the very same entries, which the logbook already
  holds. Each message's address and key come from the POST alone (its key is
  Meta's own message id), so the docking station decides it once however
  often it comes. The cost, accepted: someone holding a captured POST can
  replay it, and each replay spends the relay's write bound (600 a minute),
  so a flood of replays could get Meta's real POSTs a 429 until it stops.
- **The handshake is answered unread.** Meta's `GET` is answered straight to
  the socket without reading any body, at most 8 at once, and a query that
  doesn't decode is refused, so no request can hold a connection open or
  stop the program.
- **The translator reads one POST alone.** A reply quotes its message by id
  with the author unknown: the POST doesn't say who wrote what it quotes.
  Meta's group webhook carries no mentions, so whether a group message is for
  the agent is not known; a one-to-one chat is always for it.
- **Each message says where a post back goes.** A group's posts go to the
  group, and a one-to-one chat's to the sender's phone number, both from the
  business number the message came to: a `whatsapp-business` post endpoint pinning
  `phone_number_id`, `recipient_type` and `to`, built by
  is_whatsapp_business_vocabulary. The posting program never supplies these, so it
  can't aim a post at another conversation. A sender Meta gives no phone number for (one with a username)
  has no endpoint, so the flight director refuses a post there. Their user
  id is never used instead: Meta reads `to` as digits only, and
  `AU.1234567890123456789` would reach whoever owns 1234567890123456789.
- **The secrets can't be read back.** `MetaAppSecret` and
  `WebhookVerifyToken` each do their one check and have no getter, and nothing
  logs a query string, so the verify token never reaches a log.

## Running it

```
CREDENTIALS_DIRECTORY=<holds meta-app-secret and whatsapp-verify-token> \
WHATSAPP_PHONE_NUMBER_ID=<from GET /<WABA id>/phone_numbers> \
LOGBOOK_SOCKET=<the logbook writer's socket, an absolute path> \
RAW_DELIVERIES_ROOT=<an absolute path to a folder used for nothing else, this user's, mode 0700, outside the logbook and its backups> \
  dart run is_whatsapp_business_relay:whatsapp-business-relay
```

It listens on `127.0.0.1:8088` for a TLS proxy in front, which must time out
header reads and log neither headers nor bodies. The callback is
`https://<host>/whatsapp/webhook`, set as the phone number's
`override_callback_uri`. The logbook's sender table must let the relay's user
write `whatsapp-business-event`.
