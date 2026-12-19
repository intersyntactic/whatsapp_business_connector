import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart' show Kind;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_whatsapp_linked_session/is_whatsapp_linked_session.dart';
import 'package:test/test.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

import 'support/fixtures.dart';

/// How the stand-in logbook answers a write.
enum _Answer { ok, refusedKind, failed, silent }

/// A logbook writer on a Unix socket: the request
/// `<kind>\n<previous>\n<body>` to the end of the stream, then one line.
final class _Logbook {
  _Logbook._(this._server, this.path, this._dir);

  static Future<_Logbook> start() async {
    final dir = await Directory.systemTemp.createTemp('linked-session');
    final path = '${dir.path}/w.sock';
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    final logbook = _Logbook._(server, path, dir);
    server.listen(logbook._serve);
    return logbook;
  }

  final ServerSocket _server;
  final Directory _dir;
  final String path;

  _Answer answer = _Answer.ok;

  /// Each entry the stand-in took, as its kind and body.
  final entries = <(Kind, Uint8List)>[];

  Future<void> _serve(Socket s) async {
    final b = BytesBuilder();
    await s.forEach(b.add);
    final request = b.takeBytes();
    final first = request.indexOf(0x0a);
    final second = request.indexOf(0x0a, first + 1);
    final line = switch (answer) {
      _Answer.ok => 'ok ${ObjectId.of(request).hex}',
      _Answer.refusedKind => 'refused kind whatsapp-linked-event for user 1000',
      _Answer.failed => 'failed disk',
      _Answer.silent => '',
    };
    if (answer == _Answer.ok) {
      entries.add((
        Kind.read(utf8.decode(request.sublist(0, first)))!,
        Uint8List.sublistView(request, second + 1),
      ));
    }
    s.write(line.isEmpty ? '' : '$line\n');
    await s.close();
  }

  Future<void> stop() async {
    await _server.close();
    await _dir.delete(recursive: true);
  }
}

void main() {
  late _Logbook logbook;
  setUp(() async => logbook = await _Logbook.start());
  tearDown(() => logbook.stop());

  Future<void> Function(ReceivedMessage) deliver({
    LooksUpLids lookUpLids = _lookUpNothing,
  }) => recordReceived(
    account: ours,
    write: LogbookWriter(logbook.path).write,
    lookUpLids: lookUpLids,
    now: () => DateTime.utc(2026, 12, 18, 6, 45),
  );

  /// The last entry's delivery, as JSON.
  Object? lastDelivery() {
    final body = logbook.entries.last.$2;
    return jsonDecode(utf8.decode(body.sublist(body.indexOf(0x0a) + 1)));
  }

  test('records a message as one whatsapp-linked-event entry, translated, '
      'its delivery after the head', () async {
    final message = received();
    await deliver()(message);
    final (kind, body) = logbook.entries.single;
    expect('$kind', 'whatsapp-linked-event');
    final delivery = switch (RelayedDelivery.read(
      ObjectId.of(Uint8List(1)),
      kind,
      body,
    )) {
      EntryRead(:final value) => value,
      final other => fail('entry did not read: $other'),
    };
    expect(delivery.event.source, whatsAppLinkedSource);
    expect(delivery.event.bytes, recorded(message));
    expect(delivery.translation.translations.items.single, isA<Translated>());
  });

  for (final (name, answer) in [
    ('refuses the kind', _Answer.refusedKind),
    ('fails', _Answer.failed),
    ('answers nothing', _Answer.silent),
  ]) {
    test('throws when the logbook $name, so the message is not taken as '
        'handled', () async {
      logbook.answer = answer;
      await expectLater(deliver()(received()), throwsA(isA<NotRecorded>()));
    });
  }

  test('a message the phone sends by phone number alone is recorded under the '
      'LID an earlier message paired it with', () async {
    final record = deliver();
    await record(
      received(
        id: '3EB0AAAAAAAAAAAAAAA1',
        chat: theirPhone,
        chatInOtherForm: theirLid,
      ),
    );
    await record(
      received(
        id: '3EB0AAAAAAAAAAAAAAA2',
        chat: theirPhone,
        sender: theirPhone,
      ),
    );
    final second = jsonDecode(
      utf8.decode(
        logbook.entries.last.$2.sublist(
          logbook.entries.last.$2.indexOf(0x0a) + 1,
        ),
      ),
    );
    expect(second, containsPair('chatInOtherForm', theirLid));
    expect(second, containsPair('senderInOtherForm', theirLid));
  });

  group('a message the phone sends by phone number alone, with no pair '
      'known', () {
    ReceivedMessage fromPhone() => received(
      id: '3EB0AAAAAAAAAAAAAAA3',
      chat: theirPhone,
      sender: ourPhone,
      fromThisAccount: true,
    );

    test('is recorded under the LID a lookup finds, and the pair is kept, '
        'so the next message asks nothing', () async {
      final asked = <List<UserAtServerJid>>[];
      final record = deliver(
        lookUpLids: lidsLookedUpWith((lookup, users) async {
          asked.add(users);
          expect(lookup, UserSyncLookup.userInfo);
          return [
            (user: _jid(theirPhone), devices: const [], lid: _jid(theirLid)),
          ];
        }),
      );
      await record(fromPhone());
      expect(lastDelivery(), containsPair('chatInOtherForm', theirLid));
      expect(lastDelivery(), containsPair('senderInOtherForm', ourLid));
      await record(fromPhone());
      expect(asked, [
        [_jid(theirPhone)],
      ]);
    });

    test(
      'asks nothing when the stanza or an earlier message gave the pair',
      () async {
        var asked = 0;
        final record = deliver(
          lookUpLids: (phoneNumbers) async {
            asked++;
            return const {};
          },
        );
        await record(received(chat: theirPhone, chatInOtherForm: theirLid));
        await record(received(chat: theirPhone, sender: theirPhone));
        expect(asked, 0);
        expect(lastDelivery(), containsPair('senderInOtherForm', theirLid));
      },
    );

    for (final (name, LooksUpUsers lookUpUsers) in [
      (
        'times out in the client',
        (lookup, users) async => throw const InfoQueryTimedOut(IqId('any-id')),
      ),
      (
        'goes unanswered',
        (lookup, users) async =>
            throw const InfoQueryUnanswered(IqId('any-id')),
      ),
      (
        'loses its connection',
        (lookup, users) async =>
            throw const SocketException('connection dropped'),
      ),
      (
        'finds no LID',
        (lookup, users) async => [
          (user: _jid(theirPhone), devices: const <DeviceJid>[], lid: null),
        ],
      ),
      ('answers for no one', (lookup, users) async => const []),
    ]) {
      test(
        'is recorded under the phone number when the lookup $name',
        () async {
          await deliver(lookUpLids: lidsLookedUpWith(lookUpUsers))(fromPhone());
          expect(lastDelivery(), isNot(contains('chatInOtherForm')));
          expect(lastDelivery(), containsPair('chat', theirPhone));
        },
      );
    }

    test('is recorded under the phone number when the lookup never answers, '
        'once the timeout passes', () async {
      final never = Completer<List<UserSyncEntry>>();
      await deliver(
        lookUpLids: lidsLookedUpWith(
          (lookup, users) => never.future,
          timeout: const Duration(milliseconds: 20),
        ),
      )(fromPhone());
      expect(lastDelivery(), isNot(contains('chatInOtherForm')));
      expect(logbook.entries, hasLength(1));
    });
  });
}

Future<Map<UserAtServerJid, UserAtServerJid>> _lookUpNothing(
  List<UserAtServerJid> phoneNumbers,
) async => const {};

UserAtServerJid _jid(String text) => switch (Jid.parse(text)) {
  final UserAtServerJid jid => jid,
  final other => throw ArgumentError.value(other, 'text'),
};
