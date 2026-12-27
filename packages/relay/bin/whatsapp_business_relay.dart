/// Runs the WhatsApp relay: answers Meta's sign-up handshake, checks each
/// webhook POST, records it in the logbook, and only then answers Meta.
///
/// Run behind TLS (a reverse proxy): Meta calls only https. The proxy must
/// time out header reads (dart:io doesn't) and must log neither headers nor
/// bodies. The callback is `https://<host>/whatsapp/webhook`, set as the
/// phone number's `override_callback_uri`, so this number's webhooks come
/// here and no other number's change.
///
///   CREDENTIALS_DIRECTORY            from systemd's LoadCredential=; holds
///     meta-app-secret                  the Meta app's secret, which keys
///                                      X-Hub-Signature-256
///     whatsapp-verify-token            the token set with the callback
///                                    Both required; either missing aborts
///   WHATSAPP_PHONE_NUMBER_ID=…       the one business number taken, as
///                                    `GET /<WABA id>/phone_numbers` lists
///                                    it. Required; a non-id aborts
///   LOGBOOK_SOCKET=/path             the logbook writer's socket, an
///                                    absolute path; its sender table must
///                                    let this user send `whatsapp-business-event`
///   RAW_DELIVERIES_ROOT=/path        the folder the bytes of each delivery
///                                    are kept in for 30 days; it must
///                                    exist, be this user's and open to no
///                                    one else (0700), outside the logbook
///                                    and its backups. Required
///   PORT=8088                        optional; 8088 when unset
///   HOST=127.0.0.1                   optional; loopback, for a proxy on
///                                    this machine
library;

import 'dart:io';

import 'package:is_relay/is_relay.dart';
import 'package:is_whatsapp_business_relay/is_whatsapp_business_relay.dart';
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart';

Never _abort(String why) {
  stderr.writeln('abort: $why');
  exit(78);
}

Future<void> main() async {
  final env = Platform.environment;

  final credentials = env['CREDENTIALS_DIRECTORY'] ?? '';
  if (credentials.isEmpty) _abort('CREDENTIALS_DIRECTORY is not set');
  String readCredential(String name) {
    try {
      return File('$credentials/$name').readAsStringSync();
    } on FileSystemException {
      _abort('no credential $name');
    }
  }

  final secret =
      MetaAppSecret.parse(readCredential('meta-app-secret')) ??
      _abort('credential meta-app-secret is empty');
  final verifyToken =
      WebhookVerifyToken.parse(readCredential('whatsapp-verify-token')) ??
      _abort('credential whatsapp-verify-token is empty');

  final rawPhone = env['WHATSAPP_PHONE_NUMBER_ID'] ?? '';
  final phone =
      PhoneNumberId.parse(rawPhone) ??
      _abort('WHATSAPP_PHONE_NUMBER_ID "$rawPhone" is not a phone number id');

  final logbook =
      LogbookSocket.parse(env['LOGBOOK_SOCKET'] ?? '') ??
      _abort('LOGBOOK_SOCKET is not an absolute path');

  final rawDeliveries =
      RawDeliveriesInDayFolders.open(
        Directory(env['RAW_DELIVERIES_ROOT'] ?? ''),
      ) ??
      _abort(
        'RAW_DELIVERIES_ROOT is not an existing folder open only to this user',
      );

  final rawPort = env['PORT'] ?? '';
  final port = rawPort.isEmpty ? 8088 : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    _abort('PORT "$rawPort" is not a port number');
  }
  final rawHost = env['HOST'] ?? '';
  final address =
      InternetAddress.tryParse(rawHost.isEmpty ? '127.0.0.1' : rawHost) ??
      _abort('HOST "$rawHost" is not an IP address');

  final relay = whatsAppRelayServer(
    check: WhatsAppDeliveryCheck(secret: secret, phoneNumberId: phone),
    rawDeliveries: rawDeliveries,
    logbook: logbook,
  );
  final server = await HttpServer.bind(address, port);
  stdout.writeln(
    'whatsapp relay for $phone on ${address.address}:${server.port}',
  );
  if (!address.isLoopback) {
    // Plain HTTP: signed bodies cross the wire in clear unless a TLS proxy
    // is the only thing that can reach this port.
    stderr.writeln(
      'warning: serving plain HTTP on ${address.address}, not loopback',
    );
  }
  await serveWhatsAppRelay(server, relay, verifyToken);
}
