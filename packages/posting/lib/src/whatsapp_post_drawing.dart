/// How an approved WhatsApp post is drawn into the bodies of the Cloud API
/// requests that send it: generic over the post shape the request carries,
/// so a variant signed off after this was built draws all the same.
library;

import 'package:characters/characters.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show
        AnswerToDrawingRequest,
        DrawnPost,
        EscapeTable,
        PostContent,
        PostAsWebRequests,
        PostEndpoint,
        PostShape,
        PostText,
        RefusedToDraw,
        TextSource,
        WhyNotDrawn,
        drawFromShape,
        textSlotSources;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show EntryId, TrajectoryId;
import 'package:is_whatsapp_business_vocabulary/is_whatsapp_business_vocabulary.dart'
    show whatsAppPlatform;

/// The answer to the logbook entry [drawingRequest] in [trajectory]: [content]
/// drawn into one body per message under [shape], to [to], or a refusal.
///
/// This program only cuts the text into pieces; [drawFromShape] fills each
/// body from the shape's data (its literals, each pinned value from [to],
/// which is the relay's and never this program's, the trajectory's id, and
/// the piece in the text slot, escaped by the slot's table). It cuts
/// [textSlotSources], the sources the flight director checks a slot
/// against, after each `\r\n` and lone `\r` becomes `\n`: when [shape] has a
/// [PostShape.footerJoin], the text, that join and the footer as one, so a
/// short footed post is one message; otherwise the text and the footer
/// separately, so the footer is messages of its own.
///
/// A piece is at most the slot's `maxLength` UTF-16 code units, escaped. A
/// long text is cut only between grapheme clusters, at the last whitespace
/// past halfway when there is one; a cluster longer than a whole message,
/// the one thing cut inside a character, is cut between code points.
/// Whitespace at a cut is dropped, and a piece left blank is not sent.
///
/// [WhyNotDrawn.unknownShape] when [shape] isn't WhatsApp's, its posts don't
/// go as web requests, it has other than exactly one text slot, it cuts no
/// slot from a post's text, or [drawFromShape] can't fill it (a list
/// whose items a program must choose, a
/// template that holds itself, or [to] not an endpoint the shape takes). [WhyNotDrawn.tooLong] when the post needs more messages
/// than [PostShape.maxRequestsPerPost], or one code point escapes longer
/// than a message.
AnswerToDrawingRequest drawWhatsAppPost({
  required PostShape shape,
  required PostEndpoint to,
  required TrajectoryId trajectory,
  required EntryId drawingRequest,
  required PostContent content,
}) {
  RefusedToDraw refuse(WhyNotDrawn why) => RefusedToDraw(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    why: why,
  );

  final slot = switch (shape.textSlots) {
    [final only] => only,
    _ => null,
  };
  final sources = textSlotSources(shape, content, TextSource.post);
  if (shape.platform != whatsAppPlatform ||
      shape.delivery is! PostAsWebRequests ||
      slot == null ||
      sources == null) {
    return refuse(WhyNotDrawn.unknownShape);
  }
  final table = _escaper(slot.escape);
  final pieces = <String>[];
  for (final source in sources) {
    final cut = _cut(source, slot.maxLength, table);
    if (cut == null) return refuse(WhyNotDrawn.tooLong);
    pieces.addAll(cut);
  }
  if (pieces.length > shape.maxRequestsPerPost) {
    return refuse(WhyNotDrawn.tooLong);
  }
  final bodies = [
    for (final piece in pieces)
      drawFromShape(
        shape: shape,
        to: to,
        trajectory: trajectory,
        // _cut keeps only pieces PostText.parse takes.
        text: PostText.parse(piece)!,
      ),
  ];
  // Every piece fits the slot, so a null is the shape or the endpoint.
  if (bodies.contains(null)) return refuse(WhyNotDrawn.unknownShape);
  // The text is never blank, so there is at least one piece.
  return DrawnPost.of(
    trajectory: trajectory,
    drawingRequest: drawingRequest,
    bodies: bodies.nonNulls.toList(),
  )!;
}

/// An escape table's escaped length of each code point.
typedef _Escaper = ({int Function(int) size});

_Escaper _escaper(EscapeTable table) =>
    (size: (rune) => table.escape(String.fromCharCode(rune)).text.length);

/// [s] cut into pieces whose escaped form is at most [max] code units, as
/// [drawWhatsAppPost] describes; null when one code point alone escapes
/// longer than [max]. Blank [s] gives no pieces.
List<String>? _cut(String s, int max, _Escaper table) {
  int sizeOf(String cluster) =>
      cluster.runes.fold(0, (n, r) => n + table.size(r));
  final clusters = s.characters.toList();
  final pieces = <String>[];
  var start = 0;
  while (true) {
    while (start < clusters.length && _isGap(clusters[start])) {
      start++;
    }
    if (start == clusters.length) return pieces;
    if (sizeOf(clusters[start]) > max) {
      final runs = _cutBetweenCodePoints(clusters[start], max, table);
      if (runs == null) return null;
      pieces.addAll(runs);
      start++;
      continue;
    }
    var end = start;
    var size = 0;
    int? gapPastHalfway;
    while (end < clusters.length) {
      if (size > max ~/ 2 && _isGap(clusters[end])) gapPastHalfway = end;
      final next = size + sizeOf(clusters[end]);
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
/// of at most [max] escaped code units, leaving out any run that is blank;
/// null when one code point alone is longer.
List<String>? _cutBetweenCodePoints(String cluster, int max, _Escaper table) {
  final runs = <String>[];
  final run = StringBuffer();
  var size = 0;
  void flush() {
    if (PostText.parse(run.toString()) != null) runs.add(run.toString());
    run.clear();
    size = 0;
  }

  for (final rune in cluster.runes) {
    final n = table.size(rune);
    if (n > max) return null;
    if (size + n > max) flush();
    run.writeCharCode(rune);
    size += n;
  }
  flush();
  return runs;
}

/// Whether [cluster] is whitespace that post text also calls blank, so a
/// cut may drop it.
bool _isGap(String cluster) =>
    cluster.trim().isEmpty && PostText.parse(cluster) == null;
