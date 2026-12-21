import 'package:licoup/src/contracts/target_candidate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'local candidates and supported SSH VM candidates enter conversations',
    () {
      final workingDirectory = _guestPath(['srv', 'project']);
      final local = TargetCandidate(
        target: 'codex',
        label: 'Codex',
        kind: 'cli',
        status: 'detected',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
      );
      final remote = TargetCandidate(
        target: 'codex',
        label: 'Remote Codex',
        kind: 'cli',
        status: 'detected',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
        location: 'docker',
      );
      final virtualMachine = TargetCandidate(
        target: 'openclaw',
        label: 'OpenClaw',
        kind: 'cli',
        status: 'configured',
        configured: true,
        confidence: 1,
        binaryPath: 'openclaw',
        adapterStatus: 'implemented',
        adapterCapabilities: const {'conversationDriver': 'implemented'},
        location: 'virtual-machine',
        manual: true,
        runtimeConnection: {
          'kind': 'ssh',
          'host': 'vm.example',
          'remoteExecutable': 'openclaw',
          'workingDirectory': workingDirectory,
        },
      );
      final automaticVirtualMachine = TargetCandidate(
        target: 'hermes',
        label: 'Hermes Agent',
        kind: 'cli',
        status: 'detected',
        configured: true,
        confidence: 1,
        binaryPath: 'hermes',
        adapterStatus: 'implemented',
        adapterCapabilities: const {'conversationDriver': 'implemented'},
        location: 'virtual-machine',
        scanSource: 'virtual-machine-orbstack',
        runtimeConnection: {
          'kind': 'ssh',
          'host': 'orb',
          'remoteExecutable': 'hermes',
          'workingDirectory': workingDirectory,
          'runtimeProtocol': 'hermes-tui-gateway',
        },
      );
      final absentLocal = TargetCandidate(
        target: 'openclaw',
        label: 'OpenClaw',
        kind: 'cli',
        status: 'not-detected',
        configured: false,
        confidence: 0.15,
        adapterStatus: 'implemented',
      );
      final unsupportedVirtualMachine = TargetCandidate(
        target: 'codex',
        label: 'Codex',
        kind: 'cli',
        status: 'configured',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
        location: 'virtual-machine',
        runtimeConnection: {
          'kind': 'ssh',
          'host': 'vm.example',
          'remoteExecutable': 'codex',
          'workingDirectory': workingDirectory,
        },
      );

      expect(local.isConversationAgent, isTrue);
      expect(remote.isConversationAgent, isFalse);
      expect(virtualMachine.isConversationAgent, isTrue);
      expect(virtualMachine.canRelayRuntime, isTrue);
      expect(virtualMachine.remoteWorkingDirectory, workingDirectory);
      expect(automaticVirtualMachine.isConversationAgent, isFalse);
      expect(absentLocal.isConversationAgent, isFalse);
      expect(unsupportedVirtualMachine.isConversationAgent, isFalse);
    },
  );

  test('Hermes VM accepts only its fixed TUI Gateway runtime protocol', () {
    final workingDirectory = _guestPath(['workspace']);
    TargetCandidate candidate(String target, String protocol) =>
        TargetCandidate(
          target: target,
          label: target,
          kind: 'vm-cli',
          status: 'detected',
          configured: true,
          confidence: 1,
          binaryPath: _guestPath(['venv', 'bin', 'python']),
          adapterStatus: 'implemented',
          adapterCapabilities: const {'conversationDriver': 'implemented'},
          location: 'virtual-machine',
          runtimeConnection: {
            'kind': 'ssh',
            'host': 'orb',
            'user': 'agent-vm',
            'remoteExecutable': _guestPath(['venv', 'bin', 'python']),
            'workingDirectory': workingDirectory,
            'runtimeProtocol': protocol,
          },
        );

    expect(
      candidate(
        'hermes',
        'hermes-tui-gateway',
      ).hasValidVirtualMachineConnection,
      isTrue,
    );
    expect(
      candidate(
        'openclaw',
        'hermes-tui-gateway',
      ).hasValidVirtualMachineConnection,
      isFalse,
    );
    expect(
      candidate('hermes', 'arbitrary-command').hasValidVirtualMachineConnection,
      isFalse,
    );
  });

  test(
    'non-chat IDE hosts (code/vscode) and unsupported drivers never enter conversations',
    () {
      final vscodeDetected = TargetCandidate(
        target: 'code',
        label: 'Visual Studio Code IDE',
        kind: 'desktop-agent',
        status: 'detected',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
      );
      final vscodeSynthesized = TargetCandidate.synthesizedHistory('code');
      final unsupportedDriver = TargetCandidate(
        target: 'workbuddy',
        label: 'WorkBuddy Desktop',
        kind: 'desktop-agent',
        status: 'detected',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
        adapterCapabilities: const {'conversationDriver': 'unsupported'},
      );
      final supportedGrok = TargetCandidate(
        target: 'grok',
        label: 'Grok Build',
        kind: 'cli',
        status: 'configured',
        configured: true,
        confidence: 1,
        adapterStatus: 'implemented',
        adapterCapabilities: const {'conversationDriver': 'implemented'},
      );

      expect(vscodeDetected.visibleInClient, isFalse);
      expect(vscodeDetected.isConversationAgent, isFalse);
      expect(vscodeSynthesized.visibleInClient, isFalse);
      expect(vscodeSynthesized.isConversationAgent, isFalse);
      expect(unsupportedDriver.isConversationAgent, isFalse);
      expect(supportedGrok.visibleInClient, isTrue);
      expect(supportedGrok.isConversationAgent, isTrue);
    },
  );
}

String _guestPath(List<String> segments) => ['', ...segments].join('/');
