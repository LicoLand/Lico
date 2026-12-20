import 'dart:convert';

final class PersistentTurnDiagnosticFailure {
  const PersistentTurnDiagnosticFailure({
    required this.code,
    required this.stage,
    required this.component,
    required this.retryable,
    required this.recovery,
    this.message = '',
  });

  final String code;
  final String stage;
  final String component;
  final bool? retryable;
  final String recovery;
  final String message;
}

PersistentTurnDiagnosticFailure? persistentTurnDiagnosticFailure(
  String content,
) {
  try {
    final decoded = jsonDecode(content);
    if (decoded is! Map) return null;
    final code = (decoded['code'] ?? '').toString().trim();
    if (code.isEmpty) return null;
    return PersistentTurnDiagnosticFailure(
      code: code,
      stage: (decoded['stage'] ?? '').toString().trim(),
      component: (decoded['component'] ?? '').toString().trim(),
      retryable: decoded['retryable'] is bool
          ? decoded['retryable'] as bool
          : null,
      recovery: (decoded['recovery'] ?? '').toString().trim(),
      message: (decoded['message'] ?? '').toString().trim(),
    );
  } catch (_) {
    return null;
  }
}

String redactConversationPaths(String text) => text
    .replaceAll(
      RegExp(r'/(?:Users|home|var|private|tmp)/[^\s,;:"\)]+'),
      '[path]',
    )
    .replaceAll(RegExp(r'[A-Za-z]:\\[^\s,;:"\)]+'), '[path]')
    .trim();
