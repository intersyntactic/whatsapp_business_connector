# is_whatsapp_relay

WhatsApp's relay for Meta's Cloud API, built on
[is_relay](https://pub.dev/packages/is_relay)'s `RelayServer`: it checks each
webhook POST, records it in the logbook whole, with one translation per item
in its head, and only then answers Meta.

```
Meta ──POST (X-Hub-Signature-256)──▶ RelayServer ──one entry per POST──▶ logbook
     ──GET  (hub.* handshake)──────▶ answered in front of it
```

- **Meta's bytes are kept as sent.** One POST can carry several messages and
  statuses. It is recorded as one `whatsapp-event` entry: the head lists a
  translation per item, in order, and the body is the POST untouched, so the
  logbook can show what Meta sent.
- **The signature proves the app, not the number.** One Meta app serves every
  number on the business account, so after the HMAC check every `messages`
  change must be for `WHATSAPP_PHONE_NUMBER_ID`. A POST for another number is
  refused with 403 and logged as an `alarm:` line: only a callback set wrongly
  sends one.
- **No replay cache.** Meta's signature carries no time, so a captured POST
  stays validly signed. A repeat is recorded again, and the docking station
  decides each message once by its event key, which is Meta's own message id.
- **The translator reads one POST alone.** A reply quotes its message by id
  with the author unknown: the POST doesn't say who wrote what it quotes.
  Meta's group webhook carries no mentions, so whether a group message is for
  the agent is not known; a one-to-one chat is always for it.
- **The secrets can't be read back.** `MetaAppSecret` and
  `WebhookVerifyToken` each do their one check and have no getter, and nothing
  logs a query string, so the verify token never reaches a log.

## Running it

```
CREDENTIALS_DIRECTORY=<holds meta-app-secret and whatsapp-verify-token> \
WHATSAPP_PHONE_NUMBER_ID=<from GET /<WABA id>/phone_numbers> \
LOGBOOK_SOCKET=<the logbook writer's socket, an absolute path> \
  dart run is_whatsapp_relay:whatsapp-relay
```

It listens on `127.0.0.1:8088` for a TLS proxy in front, which must time out
header reads and log neither headers nor bodies. The callback is
`https://<host>/whatsapp/webhook`, set as the phone number's
`override_callback_uri`. The logbook's sender table must let the relay's user
write `whatsapp-event`.
