import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_flight_director_entries/is_flight_director_entries.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show whatsAppPlatform;
import 'package:test/test.dart';

import '../bin/whatsapp_business_post_drawing.dart' as program;
import 'support/fixtures.dart';

/// `answer-requests` against the logbook service itself: that WhatsApp's
/// platform and drawing are the ones it runs, under the kinds and exit codes
/// its service is set up for. is_post_drawing_loop tests the loop.
void main() {
  final me = Process.runSync('id', ['-un']).stdout.toString().trim();
  const request = 'drawing-request.whatsapp-business';
  const answer = 'answer-to-drawing-request.whatsapp-business';
  // One user is the flight director and the drawing program here.
  const extendsLines = 'extends: $request -\nextends: $answer $request\n';

  late Directory dir;
  // Unix socket paths are short, about 104 bytes on macOS.
  setUp(() => dir = Directory('/tmp').createTempSync('wd'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Starts the logbook service with [senders], and gives what stops it.
  Future<Future<void> Function()> serve(String senders) async {
    final folder = Directory('${dir.path}/logbook')..createSync();
    File('${dir.path}/senders').writeAsStringSync(senders);
    final process = await Process.start(
      Platform.resolvedExecutable,
      ['run', 'is_logbook_service:service'],
      environment: {
        'LOGBOOK_DIR': folder.path,
        'LOGBOOK_SOCKET': '${dir.path}/w.sock',
        'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
        'LOGBOOK_SENDERS': '${dir.path}/senders',
      },
    );
    Future<void> stop() async {
      process.kill();
      await process.exitCode;
    }

    addTearDown(stop);
    final said = StringBuffer();
    process.stderr.transform(utf8.decoder).listen(said.write);
    final listening = Completer<void>();
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (line.startsWith('code ') && !listening.isCompleted) {
              listening.complete();
            }
          },
          onDone: () {
            if (!listening.isCompleted) {
              listening.completeError(StateError('no logbook: $said'));
            }
          },
        );
    await listening.future.timeout(const Duration(seconds: 60));
    return stop;
  }

  Future<int> answerRequests(StringSink err) => program.run(
    ['answer-requests'],
    environment: {
      'LOGBOOK_READ_SOCKET': '${dir.path}/r.sock',
      'LOGBOOK_WRITE_SOCKET': '${dir.path}/w.sock',
    },
    out: StringBuffer(),
    err: err,
  );

  final asked = DrawingRequest.of(
    proposal: EntryId.parse('1'.padLeft(64, '0'))!,
    trajectory: TrajectoryId.parse('a' * 64)!,
    shape: postShape,
    to: toPerson,
    content: PostContent(text: PostText.parse('hello')!),
  )!;

  Future<void> ask() async {
    final result = await LogbookWriter('${dir.path}/w.sock')
        .write(asked.kind, asked.toEntryBody());
    expect(result, isA<Written>());
  }

  test('answers a request as the flight director would grant, and gives 1 '
      'when the logbook goes away', () async {
    final stop = await serve(
      '$me $request $answer\n${extendsLines}reads: $me *\n',
    );
    await ask();
    final err = StringBuffer();
    final code = answerRequests(err);
    final answers = LogbookReader('${dir.path}/r.sock')
        .subscribe(kinds: {DrawingRequest.answerKindFor(whatsAppPlatform)});
    final entry = await answers
        .where((item) => item is Entry)
        .cast<Entry>()
        .first
        .timeout(const Duration(seconds: 20));
    final drawn = AnswerToDrawingRequest.fromJson(
      JsonValue.decode(utf8.decode(entry.body)),
    );
    final grant = OrdinaryPostGrant.of(
      shape: asked.shape,
      to: asked.to,
      asAccount: Account.parse('enspyr')!,
      trajectory: asked.trajectory,
      drawn: drawn as DrawnPost, // cast-ok: a refusal fails the test
    );
    expect(sentUnder(grant!).map(bodyText), ['hello']);
    await stop();
    expect(await code.timeout(const Duration(seconds: 20)), 1);
    expect(err.toString(), isNot(contains('hello')));
    // infra's deploy waits for this to know that the program has started.
    expect(
      err.toString(),
      startsWith('whatsapp-business-post-drawing: caught up: '),
    );
  });

  test('gives 78 when the sender table lets it write no answer', () async {
    await serve('$me $request\n${extendsLines}reads: $me *\n');
    await ask();
    final err = StringBuffer();
    expect(await answerRequests(err).timeout(const Duration(seconds: 20)), 78);
    expect(err.toString(), contains(answer));
  });

  test(
    'gives 78 without the sockets set, and 1 with no logbook there',
    () async {
      final unset = await program.run(
        ['answer-requests'],
        environment: const {},
        out: StringBuffer(),
        err: StringBuffer(),
      );
      expect(unset, 78);
      expect(await answerRequests(StringBuffer()), 1);
    },
  );
}
