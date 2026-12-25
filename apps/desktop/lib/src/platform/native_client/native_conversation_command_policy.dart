/// The 7 non-conversation CLI domains that MUST execute through isolated
/// one-shot OS processes (`licoup <domain> ... --json`) with zero dependency
/// on the persistent `conversation serve --stdio` pipe.
const Set<String> isolatedOneShotCliDomains = {
  'targets',
  'statistics',
  'gateway',
  'network',
  'extensions',
  'migrate',
  'system',
};

/// The generic command runner is a stateless boundary. Conversation namespaces
/// are admitted only by the semantic conversation port, including when an
/// injected one-shot executor is present. Canonical `conversation mcp` and
/// `conversation subagents` sub-domains are stateless/control CLI operations.
bool nativeCliTargetsConversation(List<String> arguments) =>
    switch (arguments) {
      ['conversation', 'mcp', ...] ||
      ['conversation', 'subagents', ...] => false,
      ['agent', 'conversation', ...] || ['conversation', ...] => true,
      _ => false,
    };

/// Whether [arguments] belongs to one of the 7 isolated short-command domains.
bool nativeCliTargetsIsolatedDomain(List<String> arguments) =>
    arguments.isNotEmpty && isolatedOneShotCliDomains.contains(arguments.first);

/// Ensures isolated domain process invocations emit structured JSON output.
List<String> ensureJsonFlagForIsolatedDomain(List<String> arguments) {
  if (!nativeCliTargetsIsolatedDomain(arguments) ||
      arguments.last == '--json') {
    return arguments;
  }
  return [...arguments, '--json'];
}
