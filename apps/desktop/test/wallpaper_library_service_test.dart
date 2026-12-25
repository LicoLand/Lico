import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/platform/appearance/wallpaper_library_service.dart';
import 'package:licoup/src/platform/appearance/wallpaper_video_channel.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';

/// A one-pixel picture that turns from red to blue.
final _animatedGif = Uint8List.fromList([
  ...'GIF89a'.codeUnits,
  ...[1, 0, 1, 0, 0x80, 0, 0, 0xFF, 0, 0, 0, 0, 0xFF],
  for (final pixel in [0x44, 0x4C]) ...[
    ...[0x21, 0xF9, 4, 0, 10, 0, 0, 0],
    ...[0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, pixel, 1, 0],
  ],
  0x3B,
]);

/// Left half [left], right half [right].
Future<Uint8List> _png(ui.Color left, ui.Color right) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawRect(const ui.Rect.fromLTWH(0, 0, 32, 32), ui.Paint()..color = left)
    ..drawRect(
      const ui.Rect.fromLTWH(32, 0, 32, 32),
      ui.Paint()..color = right,
    );
  final image = await recorder.endRecording().toImage(64, 32);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(wallpaperVideoChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory root;
  late Directory library;
  late PortableDataRoot data;
  const service = WallpaperLibraryService();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('licoup-wallpapers-');
    data = PortableDataRoot(
      dataDirectoryOverride: Directory(p.join(root.path, 'data')),
    );
    library = Directory(
      p.join((await data.clientDirectory()).path, 'wallpapers'),
    );
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  Future<String> source(String name, List<int> bytes) async {
    final file = File(p.join(root.path, name));
    await file.writeAsBytes(bytes);
    return file.path;
  }

  List<String> stored() => library.existsSync()
      ? [for (final file in library.listSync()) p.basename(file.path)]
      : const [];

  Matcher failsWith(WallpaperImportFailure failure) => throwsA(
    isA<WallpaperImportException>().having(
      (error) => error.failure,
      'failure',
      failure,
    ),
  );

  test('an imported picture outlives its original and a restart', () async {
    final path = await source(
      'Two halves.png',
      await _png(const ui.Color(0xFF101820), const ui.Color(0xFFE0C040)),
    );
    final imported = await service.import(data, path);
    await File(path).delete();

    expect(imported.name, 'Two halves');
    expect(imported.kind, WallpaperKind.image);
    expect(imported.animated, isFalse);
    expect(imported.stillPath, imported.path);
    expect(imported.tones, containsAll([0x101820, 0xE0C040]));

    final reopened = await const WallpaperLibraryService().load(data);
    expect(reopened, [imported]);
    expect(reopened.single.name, imported.name);
    expect(reopened.single.tones, imported.tones);
    expect(File(reopened.single.path).existsSync(), isTrue);
  });

  test('a moving picture keeps a still and measures every frame', () async {
    final imported = await service.import(
      data,
      await source('Loop.GIF', _animatedGif),
    );
    expect(imported.kind, WallpaperKind.image);
    expect(imported.animated, isTrue);
    expect(imported.stillPath, isNot(imported.path));
    expect(imported.tones, containsAll([0xFF0000, 0x0000FF]));

    final codec = await ui.instantiateImageCodec(
      await File(imported.stillPath).readAsBytes(),
    );
    expect(codec.frameCount, 1);
    codec.dispose();
  });

  test(
    'the native host stores a video it can play and reports on it',
    () async {
      final sample = await _png(
        const ui.Color(0xFF203040),
        const ui.Color(0xFF203040),
      );
      final original = await source('Sea.mov', [1]);
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'import');
        final arguments = call.arguments as Map;
        expect(arguments['path'], original);
        for (final (path, percent) in [(original, 40), ('another.mov', 90)]) {
          await messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(
              MethodCall('importProgress', {'path': path, 'percent': percent}),
            ),
            (_) {},
          );
        }
        await File(arguments['mediaPath'] as String).writeAsBytes([2, 2]);
        await File(arguments['stillPath'] as String).writeAsBytes(sample);
        return [sample];
      });
      final progress = <int>[];
      final imported = await service.import(
        data,
        original,
        onProgress: progress.add,
      );
      expect(progress, [40]);
      expect(imported.kind, WallpaperKind.video);
      expect(imported.animated, isTrue);
      expect(p.extension(imported.path), '.mov');
      expect(await File(imported.path).readAsBytes(), [2, 2]);
      expect(File(imported.stillPath).existsSync(), isTrue);
      expect(imported.tones, [0x203040]);
    },
  );

  test('a file that cannot be used says why and leaves nothing', () async {
    await expectLater(
      service.import(data, await source('notes.png', 'text'.codeUnits)),
      failsWith(WallpaperImportFailure.unsupported),
    );
    // No native host answers, as on a platform without video wallpapers.
    await expectLater(
      service.import(data, await source('clip.mp4', [1, 2, 3])),
      failsWith(WallpaperImportFailure.unsupported),
    );
    await expectLater(
      const WallpaperLibraryService(
        maxImageBytes: 8,
      ).import(data, await source('big.gif', _animatedGif)),
      failsWith(WallpaperImportFailure.tooLarge),
    );
    await expectLater(
      service.import(data, p.join(root.path, 'gone.png')),
      failsWith(WallpaperImportFailure.unreadable),
    );
    expect(stored(), isEmpty);
    expect(await service.load(data), isEmpty);
  });

  test('removing one deletes its files and leaves the others', () async {
    final first = await service.import(
      data,
      await source('a.gif', _animatedGif),
    );
    final second = await service.import(
      data,
      await source('b.gif', _animatedGif),
    );
    expect(await service.load(data), [first, second]);
    await service.remove(data, first);
    expect(await service.load(data), [second]);
    expect(stored(), hasLength(3));
  });

  test('a damaged or unfinished import is not listed', () async {
    final kept = await service.import(
      data,
      await source('a.gif', _animatedGif),
    );
    final broken = await service.import(
      data,
      await source('b.gif', _animatedGif),
    );
    await File(broken.path).delete();
    await File(p.join(library.path, 'x.json')).writeAsString('{');
    await File(p.join(library.path, 'y.gif')).writeAsBytes(_animatedGif);
    expect(await service.load(data), [kept]);
  });
}
