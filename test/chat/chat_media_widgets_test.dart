// Slice 4 of drupapp spec 0012: photo and pin bubbles, and the attach sheet.
import 'dart:io';

import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/ui/chat_attach.dart';
import 'package:drup/features/chat/ui/widgets/chat_bubble.dart';
import 'package:drup/features/chat/ui/widgets/chat_composer.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: Center(child: child)),
  );

  ChatMessage photo({
    ChatMessageStatus status = ChatMessageStatus.sent,
    String? caption,
  }) => ChatMessage(
    id: status == ChatMessageStatus.sent ? 'm1' : null,
    clientId: 'k1',
    chatId: 'c1',
    senderId: 'me',
    kind: 'photo',
    text: caption,
    media: const ChatMedia(format: 'jpg', width: 1600, height: 1200),
    createdAt: DateTime(2026, 12, 25, 10),
    status: status,
  );

  testWidgets('a waiting photo shows its upload progress (AC-14)', (
    tester,
  ) async {
    final progress = ValueNotifier<double?>(0.4);
    await tester.pumpWidget(
      host(
        ChatBubble(
          message: photo(status: ChatMessageStatus.waiting),
          mine: true,
          ticks: ChatTicks.waiting,
          loadMedia: (_) async => null,
          uploadProgress: progress,
        ),
      ),
    );
    await tester.pump();
    expect(find.bySemanticsLabel('Sending, 40 percent'), findsOneWidget);
    progress.value = 0.9;
    await tester.pump();
    expect(find.bySemanticsLabel('Sending, 90 percent'), findsOneWidget);
  });

  testWidgets('a photo that did not load says so and tries again on tap', (
    tester,
  ) async {
    var loads = 0;
    await tester.pumpWidget(
      host(
        ChatBubble(
          message: photo(caption: 'The blue gate'),
          mine: false,
          loadMedia: (_) async {
            loads++;
            return null;
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.text("Photo didn't load. Tap to try again."), findsOneWidget);
    expect(find.text('The blue gate'), findsOneWidget);
    await tester.tap(find.text("Photo didn't load. Tap to try again."));
    await tester.pump();
    expect(loads, 2);
  });

  testWidgets('a loaded photo opens full screen with its caption', (
    tester,
  ) async {
    final file = File('${Directory.systemTemp.path}/chat_widget_test.png')
      ..writeAsBytesSync(_png);
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(
        host(
          ChatBubble(
            message: photo(caption: 'The blue gate'),
            mine: false,
            loadMedia: (_) async => file,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    await tester.tap(
      find.bySemanticsLabel('Photo. Double tap to open it full screen.'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    // The photo fills the screen, not a corner.
    expect(
      tester.getSize(find.byType(InteractiveViewer)),
      tester.view.physicalSize / tester.view.devicePixelRatio,
    );
    expect(tester.getSize(find.byTooltip('Close')), const Size(48, 48));
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.text('The blue gate'), findsWidgets);
  });

  testWidgets('a pin shows its label, with the card when no map can load '
      '(AC-17)', (tester) async {
    await tester.pumpWidget(
      host(
        ChatBubble(
          message: ChatMessage(
            id: 'm2',
            clientId: null,
            chatId: 'c1',
            senderId: 'driver',
            kind: 'location',
            location: const ChatLocation(
              lat: 6.52,
              lng: 3.37,
              label: 'Terminal 2, Ikeja',
            ),
            createdAt: DateTime(2026, 12, 25, 10),
          ),
          mine: false,
          showMap: false,
        ),
      ),
    );
    expect(find.text('Terminal 2, Ikeja'), findsOneWidget);
    expect(find.text('Open in Maps'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Location: Terminal 2, Ikeja. Double tap to open in Maps.',
      ),
      findsOneWidget,
    );
    final size = tester.getSize(find.text('Open in Maps').first);
    expect(size.height, greaterThan(0));
  });

  testWidgets('the attach button opens photo, video, gallery and Location', (
    tester,
  ) async {
    ChatAttachChoice? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposer(
                onSend: (_) {},
                onAttach: () async =>
                    picked = await showChatAttachSheet(context),
              ),
            ),
          ),
        ),
      ),
    );
    final attach = find.byTooltip('Attach a photo, video or location');
    expect(tester.getSize(attach), const Size(48, 48));
    await tester.tap(attach);
    await tester.pumpAndSettle();
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Record a video'), findsOneWidget);
    expect(find.text('Photo or video from your gallery'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    for (final row in find.byType(ListTile).evaluate()) {
      expect((row.size?.height ?? 0) >= 48, isTrue);
    }
    await tester.tap(find.text('Record a video'));
    await tester.pumpAndSettle();
    expect(picked, ChatAttachChoice.video);
  });

  testWidgets('the photo preview sends its caption', (tester) async {
    String? caption = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                caption = await Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) =>
                        ChatPhotoSendScreen(image: MemoryImage(_png)),
                  ),
                ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  By the gate  ');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(caption, 'By the gate');
  });
}

/// A 1 by 1 PNG.
final _png = Uint8List.fromList(const [
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0xF8,
  0xCF,
  0xC0,
  0xF0,
  0x1F,
  0x00,
  0x05,
  0x00,
  0x01,
  0xFF,
  0x89,
  0x99,
  0x3D,
  0x1D,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);
