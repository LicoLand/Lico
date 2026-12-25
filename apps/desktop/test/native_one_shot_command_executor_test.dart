import 'dart:io';

import 'package:licoup/src/platform/native_client/native_cli_ports.dart';
import 'package:licoup/src/platform/native_client/native_cli_runtime_context.dart';
import 'package:licoup/src/platform/native_client/native_one_shot_command_executor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one-shot process does not inherit the ambient home', () async {
    expect(Platform.environment.containsKey('HOME'), isTrue);
    final home = await Directory.systemTemp.createTemp('native-launch-');
    addTearDown(() => home.delete(recursive: true));
    final cli = File('${home.path}/licoup');
    await cli.writeAsString(r'''#!/bin/sh
test "$1" = --data-home && test "$2" = "${0%/*}" || exit 1
test "$3" = --owner-pid && test "$5" = targets && test "$6" = scan && test "$7" = --json || exit 1
printf '{"home":"%s","pid":"%s"}' "${HOME+inherited}${LICOUP_HOME+x}${LICOUP_PORTABLE_DIR+x}${LICOUP_CLIENT_PID+x}" "$4"
''');
    expect((await Process.run('chmod', ['+x', cli.path])).exitCode, 0);
    final executor = NativeOneShotCommandExecutor(
      processContext: NativeCliRuntimeContext(
        environment: const {},
        resolveCliBinary: () async => cli,
        dataDirectory: () async => home.path,
      ),
    );
    expect(await executor.execute(const ['targets', 'scan']), {
      'home': '',
      'pid': '$pid',
    });
  }, skip: Platform.isWindows);

  test('one-shot executor returns only decoded JSON projections', () async {
    final executor = NativeOneShotCommandExecutor(
      processContext: _FakeProcessContext(),
      runCliExecutable: (executable, arguments, environment) async {
        return ProcessResult(0, 0, '{"ok":true,"count":2}', '');
      },
    );

    expect(await executor.execute(const ['status']), {'ok': true, 'count': 2});
  });

  test('one-shot executor redacts process failures', () async {
    final executor = NativeOneShotCommandExecutor(
      processContext: _FakeProcessContext(),
      runCliExecutable: (executable, arguments, environment) async {
        throw ProcessException(executable, arguments, 'runtime-detail');
      },
    );

    Object? caught;
    try {
      await executor.execute(const ['status']);
    } on Object catch (error) {
      caught = error;
    }

    expect(caught.toString(), contains('could not be completed'));
    expect(caught.toString(), isNot(contains('runtime-detail')));
    expect(caught.toString(), isNot(contains('private-sidecar')));
  });

  test('one-shot executor surfaces a stable stderr failure code', () async {
    final executor = NativeOneShotCommandExecutor(
      processContext: _FakeProcessContext(),
      runCliExecutable: (executable, arguments, environment) async {
        return ProcessResult(0, 1, '', 'Error: state_newer_than_binary\n');
      },
    );

    Object? caught;
    try {
      await executor.execute(const [
        'state',
        'get',
        '--collection',
        'settings',
      ]);
    } on Object catch (error) {
      caught = error;
    }

    expect(caught.toString(), contains('lico command failed'));
    expect(caught.toString(), contains('state_newer_than_binary'));
    expect(caught.toString(), contains('exit code 1'));
  });

  test('one-shot executor keeps free-form stderr out of failures', () async {
    const fakeHome =
        '/Users/'
        'alice';
    final executor = NativeOneShotCommandExecutor(
      processContext: _FakeProcessContext(),
      runCliExecutable: (executable, arguments, environment) async {
        return ProcessResult(
          0,
          1,
          '',
          'thread panicked at $fakeHome/private/main.rs:9',
        );
      },
    );

    Object? caught;
    try {
      await executor.execute(const ['status']);
    } on Object catch (error) {
      caught = error;
    }

    expect(caught.toString(), contains('lico command failed'));
    expect(caught.toString(), isNot(contains(fakeHome)));
    expect(caught.toString(), isNot(contains('panicked')));
  });
}

class _FakeProcessContext implements NativeCliProcessContext {
  @override
  Duration get requestTimeout => const Duration(seconds: 1);

  @override
  Future<Map<String, String>?> buildEnvironment() async => null;

  @override
  Future<File?> resolveCliBinary() async => File('/private-sidecar');

  @override
  Future<Process> startProcess(
    String executable,
    List<String> arguments,
    Map<String, String>? environment, {
    ProcessStartMode mode = ProcessStartMode.normal,
  }) {
    throw UnimplementedError();
  }
}
