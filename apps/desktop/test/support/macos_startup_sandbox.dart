import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/platform/native_client/native_cli_runtime_context.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';
import 'package:path/path.dart' as p;
import 'native_launch.dart';

final class MacosStartupSandbox {
  MacosStartupSandbox._(this._environment, this._helper);

  final Map<String, String> _environment;
  final File _helper;
  final starts = <List<String>>[];
  late final root = PortableDataRoot(environmentOverride: _environment);
  late final blocked = Directory(
    p.join(
      _environment['HOME']!,
      PortableDataRoot.homeStateDirectoryName,
      'stores',
      'conversation',
      'v21',
      'conversations.sqlite3',
    ),
  );

  static final _bundle =
      Platform.environment['LICO_MACOS_APP'] ??
      Platform.environment['LICOUP_MACOS_APP'];
  static final _staged =
      Platform.environment['LICO_CLI_BIN'] ??
      Platform.environment['LICOUP_CLI_BIN'];
  static Object get skip => !Platform.isMacOS
      ? 'Requires the macOS application runtime.'
      : _bundle == null && _staged == null
      ? 'Supply a verified LICO_MACOS_APP or the staged LICO_CLI_BIN.'
      : false;

  static Future<MacosStartupSandbox> create() async {
    final temporary = await Directory.systemTemp.createTemp('licoup startup ');
    addTearDown(() => temporary.delete(recursive: true));
    final home = await temporary.resolveSymbolicLinks();
    final environment = {
      'HOME': home,
      'TMPDIR': home,
      'PATH': '/usr/bin:/bin:/usr/sbin:/sbin',
    };
    final bundle = _bundle;
    final resolver = NativeCliRuntimeContext(
      environment: {
        ...environment,
        if (bundle == null) 'LICO_CLI_BIN': _staged!,
      },
    );
    final helper = bundle == null
        ? await resolver.resolveCliBinary()
        : await resolver.resolveCliBinaryFor(
            executablePath: p.join(bundle, 'Contents', 'MacOS', 'Lico'),
            environment: environment,
            workingDirectory: '/',
          );
    if (helper == null) fail('The selected macOS CLI was not resolved');
    final sandbox = MacosStartupSandbox._(environment, helper);
    addTearDown(sandbox.stopHost);
    return sandbox;
  }

  MacosStartupSandbox reopen() => MacosStartupSandbox._(_environment, _helper);

  // Startup may schedule updates and local services. Only the temporary
  // conversation host's Unix IPC needs to cross the process boundary.
  static const _policy =
      '(version 1)(allow default)(deny network*)'
      '(allow network* (local unix-socket) (remote unix-socket))'
      '(deny file-read-data file-write* (subpath "/Users"))'
      '(allow file-read* (literal (param "HELPER")))'
      '(deny process-exec)'
      '(allow process-exec (literal (param "HELPER")) (subpath "/usr/bin") (subpath "/bin"))';
  static const _sandbox = '/usr/bin/sandbox-exec';
  late final _options = ['-D', 'HELPER=${_helper.path}', '-p', _policy];
  late final context = NativeCliRuntimeContext(
    environment: _environment,
    dataHomeSelection: root.dataHomeSelection,
    resolveCliBinary: () async => _helper,
    startCliExecutable: (binary, args, overlay) {
      starts.add(nativeCommand(args));
      return Process.start(
        _sandbox,
        [..._options, binary, ...args],
        workingDirectory: '/',
        environment: {..._environment, ...?overlay},
        includeParentEnvironment: false,
      );
    },
  );
  Future<void> stopHost() async {
    final stop = await Process.run(
      _sandbox,
      [
        ..._options,
        _helper.path,
        '--owner-pid',
        '$pid',
        'rpc',
        'conversation-host',
        '--stop',
      ],
      environment: _environment,
      includeParentEnvironment: false,
      workingDirectory: '/',
    );
    expect(stop.exitCode, 0);
  }
}
