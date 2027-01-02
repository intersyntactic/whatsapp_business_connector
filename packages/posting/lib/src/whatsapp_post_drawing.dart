/// How an agent's post is laid out for WhatsApp: its text cut into messages.
library;

import 'package:characters/characters.dart';
import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToDrawingRequest,
        DrawnPost,
        MessageContents,
        OrdinaryPostShape,
        PostContent,
        PostText,
        RefusedToDraw,
        TooManyMessages,
        UnknownShape,
        WhyNotDrawn,
        withLineFeeds;
import 'package:is_flight_director_entries/is_flight_director_entries.dart'
    show DrawingRequest;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;

import 'whatsapp_layouts.dart';

/// What joins a post's text and its footer: a blank line, so a short footed
/// post is one message.
const whatsAppFooterJoin = '\n\n';

/// The answer to [request], the logbook's entry [id].
AnswerToDrawingRequest answerTo(DrawingRequest request, EntryId id) =>
    drawWhatsAppPost(
      shape: request.shape,
      trajectory: request.trajectory,
      drawingRequest: id,
      content: request.content,
    );

/// The answer to the logbook entry [drawingRequest] in [trajectory]: what
/// goes in each message's [whatsAppTextPlace] to say [content], or a refusal.
///
/// The text, [whatsAppFooterJoin] and the footer are cut as one, after each
/// `\r\n` and lone `\r` becomes `\n`. A piece is at most [whatsAppMaxText]
/// UTF-16 code units. A long text is cut only between grapheme clusters, at
/// the last whitespace past halfway when there is one; a cluster longer than
/// a whole message, the one thing cut inside a character, is cut between code
/// points. Whitespace at a cut is dropped, and a piece left blank is not sent.
///
/// [UnknownShape] when [shape] isn't one of this connector's post layouts,
/// limited to an agency's numbers. [TooManyMessages] over
/// [whatsAppMaxMessages].
AnswerToDrawingRequest drawWhatsAppPost({
  required OrdinaryPostShape shape,
  required TrajectoryId trajectory,
  required EntryId drawingRequest,
  required PostContent content,
}) {
  RefusedToDraw refuse(WhyNotDrawn why) => RefusedToDraw(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    why: why,
  );

  // An ordinary post's shape, so never the notice.
  if (WhatsAppLayout.of(shape) == null) return refuse(const UnknownShape());
  final messages = _cut(
    withLineFeeds(
      [content.text.value, ?content.footer?.value].join(whatsAppFooterJoin),
    ),
  );
  if (messages.length > whatsAppMaxMessages) {
    return refuse(TooManyMessages.of(messages.length)!); // over one
  }
  return DrawnPost.of(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    contents: [
      for (final text in messages)
        MessageContents({whatsAppTextPlace: JsonValue.parse(text)}),
    ],
  )!; // a post's text is never blank, so there is at least one message
}

/// [s] cut into messages, as [drawWhatsAppPost] describes. Blank [s] gives
/// none.
List<String> _cut(String s) {
  const max = whatsAppMaxText;
  final clusters = s.characters.toList();
  final pieces = <String>[];
  var start = 0;
  while (true) {
    while (start < clusters.length && _isGap(clusters[start])) {
      start++;
    }
    if (start == clusters.length) return pieces;
    if (clusters[start].length > max) {
      pieces.addAll(_cutBetweenCodePoints(clusters[start]));
      start++;
      continue;
    }
    var end = start;
    var size = 0;
    int? gapPastHalfway;
    while (end < clusters.length) {
      if (size > max ~/ 2 && _isGap(clusters[end])) gapPastHalfway = end;
      final next = size + clusters[end].length;
      if (next > max) break;
      size = next;
      end++;
    }
    if (end < clusters.length && gapPastHalfway != null) end = gapPastHalfway;
    // clusters[start] is not a gap, so this stops before reaching it.
    var last = end;
    while (_isGap(clusters[last - 1])) {
      last--;
    }
    final piece = clusters.sublist(start, last).join();
    if (PostText.parse(piece) != null) pieces.add(piece);
    start = end;
  }
}

/// [cluster], longer than one message, cut into runs of whole code points
/// that each fit one, leaving out any run that is blank.
List<String> _cutBetweenCodePoints(String cluster) {
  final runs = <String>[];
  final run = StringBuffer();
  void flush() {
    if (PostText.parse(run.toString()) != null) runs.add(run.toString());
    run.clear();
  }

  for (final rune in cluster.runes) {
    final character = String.fromCharCode(rune);
    if (run.length + character.length > whatsAppMaxText) flush();
    run.write(character);
  }
  flush();
  return runs;
}

/// Whether [cluster] is whitespace that post text also calls blank, so a
/// cut may drop it.
bool _isGap(String cluster) =>
    cluster.trim().isEmpty && PostText.parse(cluster) == null;
