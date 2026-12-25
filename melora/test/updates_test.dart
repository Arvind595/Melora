import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/update/updates.dart';
import 'package:melora/update/version.dart';

final setup = utf8.encode('the setup program');

Map<String, Object?> release(
  String tag, {
  bool beta = false,
  bool draft = false,
  String file = 'Melora-1-windows-setup.exe',
  String? digest,
  String? url,
}) => {
  'tag_name': tag,
  'name': 'Melora $tag',
  'body': '## New\n- Something',
  'html_url': 'https://github.com/${Updates.repository}/releases/tag/$tag',
  'published_at': '2026-12-01T10:00:00Z',
  'prerelease': beta,
  'draft': draft,
  'assets': [
    {
      'name': file,
      'size': setup.length,
      'digest': digest ?? 'sha256:${sha256.convert(setup)}',
      'browser_download_url': url ?? 'https://github.com/${Updates.repository}/releases/download/$tag/$file',
    },
  ],
};

void main() {
  late Directory folder;
  late MeloraDatabase db;
  late SettingsStore settings;
  late DateTime now;
  var asked = 0;

  Updates updates(List<Object?> releases, {List<int>? content, int status = 200}) => Updates(
    db: db,
    settings: settings,
    folder: folder,
    fileFor: (names) => ReleaseFiles.forWindows(names, installed: true),
    current: Version.parse('1.1.0'),
    now: () => now,
    client: MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        asked++;
        return http.Response(jsonEncode(releases), status);
      }
      return http.Response.bytes(content ?? setup, 200);
    }),
  );

  setUp(() {
    folder = Directory.systemTemp.createTempSync('melora_updates_test');
    db = MeloraDatabase.memory();
    settings = SettingsStore(db, RecordStore(db));
    now = DateTime(2026, 12, 25, 12);
    asked = 0;
  });
  tearDown(() => folder.existsSync() ? folder.deleteSync(recursive: true) : null);

  test('versions are ordered as on semver.org', () {
    final ordered = [
      '1.0.0-alpha',
      '1.0.0-alpha.1',
      '1.0.0-beta',
      '1.0.0-beta.2',
      '1.0.0-beta.11',
      '1.0.0-rc.1',
      '1.0.0',
      '1.0.1',
      '1.10.0',
      '2.0.0',
    ];
    for (var i = 1; i < ordered.length; i++) {
      expect(
        Version.parse(ordered[i])! > Version.parse(ordered[i - 1])!,
        isTrue,
        reason: '${ordered[i]} after ${ordered[i - 1]}',
      );
    }
    expect(Version.parse('v1.2.3+45'), Version.parse('1.2.3'));
    expect('${Version.parse('v1.2')}', '1.2.0');
    expect(Version.parse('nightly'), isNull);
  });

  test('each channel gets the newest version meant for it', () async {
    final all = [
      release('v1.3.0-beta.1', beta: true),
      release('v1.2.0'),
      release('v1.2.1-beta.3', beta: true),
      release('v9.0.0', draft: true),
      release('v1.0.0'),
      release('website-2'),
    ];
    final one = updates(all);
    await one.check();
    expect((one.status, '${one.release!.version}'), (UpdateStatus.available, '1.2.0'));
    settings.update((s) => s.copyWith(updateChannel: UpdateChannel.beta));
    await one.check();
    expect('${one.release!.version}', '1.3.0-beta.1');
    final none = updates([release('v1.1.0'), release('v1.0.0')]);
    await none.check();
    expect((none.status, none.release), (UpdateStatus.upToDate, null));
  });

  test('asks once a day, and not at all when that is turned off', () async {
    final one = updates([release('v1.2.0')]);
    await one.checkIfDue();
    expect(asked, 1);
    now = now.add(const Duration(hours: 23));
    await one.checkIfDue();
    expect(asked, 1);
    now = now.add(const Duration(hours: 2));
    await one.checkIfDue();
    expect(asked, 2);
    // The clock was wrong, and is set back by a year.
    now = now.subtract(const Duration(days: 365));
    await one.checkIfDue();
    expect(asked, 3);
    settings.update((s) => s.copyWith(checkForUpdates: false));
    now = now.add(const Duration(days: 900));
    await one.checkIfDue();
    expect(asked, 3);
  });

  test('a failed check in the background is quiet and tried again', () async {
    final one = updates(const [], status: 500);
    await one.checkIfDue();
    expect((one.status, one.problem, one.lastCheck), (UpdateStatus.idle, null, null));
    await one.check();
    expect(one.status, UpdateStatus.failed);
    expect(one.problem, isNotNull);
  });

  test('a version that was waved away stays quiet, the next one does not', () async {
    final one = updates([release('v1.2.0')]);
    await one.check();
    expect(one.isNews, isTrue);
    one.skip();
    expect(one.isNews, isFalse);
    final later = updates([release('v1.2.1')]);
    await later.check();
    expect(later.isNews, isTrue);
  });

  test('downloads are checked before they can be started', () async {
    final good = updates([release('v1.2.0')]);
    await good.check();
    await good.download();
    expect(good.status, UpdateStatus.ready);
    expect(good.file!.readAsBytesSync(), setup);

    final bad = updates([release('v1.2.0')], content: utf8.encode('something else'));
    await bad.check();
    await bad.download();
    expect((bad.status, bad.file), (UpdateStatus.failed, null));
    expect(folder.existsSync() ? folder.listSync() : const <Object>[], isEmpty);
  });

  test('files from elsewhere or without a checksum are never offered', () async {
    for (final odd in [
      release('v1.2.0', url: 'https://example.com/Melora-1-windows-setup.exe'),
      release('v1.2.0', digest: 'none'),
      release('v1.2.0', file: 'Melora-1-arm64-v8a.apk'),
    ]) {
      final one = updates([odd]);
      await one.check();
      expect(one.release!.file, isNull);
    }
  });

  test('the right file for each phone', () {
    const names = [
      'Melora-1.2.0-arm64-v8a.apk',
      'Melora-1.2.0-armeabi-v7a.apk',
      'Melora-1.2.0-windows-setup.exe',
      'Melora-1.2.0.apk',
    ];
    expect(ReleaseFiles.forAndroid(names, ['arm64-v8a', 'armeabi-v7a']), names[0]);
    expect(ReleaseFiles.forAndroid(names, ['armeabi-v7a']), names[1]);
    expect(ReleaseFiles.forAndroid(names, ['riscv64']), names[3]);
    expect(ReleaseFiles.forAndroid(['Melora-1.2.0-beta.1.apk'], ['x86']), 'Melora-1.2.0-beta.1.apk');
    expect(ReleaseFiles.forWindows(names, installed: false), isNull);
  });
}
