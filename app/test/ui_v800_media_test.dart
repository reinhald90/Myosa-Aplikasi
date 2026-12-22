import "dart:typed_data";

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:myosa_app/app_version.dart";
import "package:myosa_app/attachment_model.dart";
import "package:myosa_app/media_player_v800.dart";
import "package:myosa_app/theme.dart";

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

Attachment _a(String name, String mime) => Attachment(
      fileName: name,
      mimeType: mime,
      bytes: Uint8List.fromList([1, 2, 3]),
    );

void main() {
  group("v8.0.0 kirim gambar, video, dan media lain", () {
    test("versi 8.4.0 build 42", () {
      expect(AppVersion.name, "8.4.0");
      expect(AppVersion.build, 42);
    });

    testWidgets("video menampilkan tombol Putar", (t) async {
      await t.pumpWidget(_wrap(MediaPlayerView(a: _a("klip.mp4", "video/mp4"))));
      expect(find.byKey(const ValueKey("media-video")), findsOneWidget);
      expect(find.text("Putar"), findsOneWidget);
      expect(find.textContaining("klip.mp4"), findsOneWidget);
    });

    testWidgets("audio menampilkan tombol putar", (t) async {
      await t.pumpWidget(_wrap(MediaPlayerView(a: _a("lagu.mp3", "audio/mpeg"))));
      expect(find.byKey(const ValueKey("media-audio")), findsOneWidget);
      expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
    });

    testWidgets("PDF dan berkas lain tampil sebagai kartu file", (t) async {
      await t.pumpWidget(_wrap(MediaPlayerView(a: _a("dok.pdf", "application/pdf"))));
      expect(find.byKey(const ValueKey("media-file")), findsOneWidget);
      expect(find.textContaining("PDF"), findsOneWidget);
    });
  });
}
