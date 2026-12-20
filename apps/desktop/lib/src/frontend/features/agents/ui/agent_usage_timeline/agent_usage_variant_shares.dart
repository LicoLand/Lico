import 'agent_usage_timeline_models.dart';

/// Sentinel key for usage whose source recorded no effort or variant.
const String agentUsageUnspecifiedVariantKey = '~unspecified';

/// One effort or sub-variant bucket of a model, summed across its sources.
class AgentUsageVariantShare {
  const AgentUsageVariantShare({
    required this.key,
    required this.totalTokens,
    required this.requestCount,
  });

  /// Native variant key, or [agentUsageUnspecifiedVariantKey].
  final String key;
  final double totalTokens;
  final int requestCount;

  bool get isUnspecified => key == agentUsageUnspecifiedVariantKey;
}

/// Sums native variant buckets per key across every source of one model.
///
/// Returns an empty list when no source recorded a variant. Otherwise the
/// buckets add up to the model's total: each source's usage outside its
/// variant buckets is counted once in an Unspecified bucket. That remainder
/// equals the native `unattributedVariantUsage` when the source reports it,
/// and still covers retained days written before the native block existed.
List<AgentUsageVariantShare> agentUsageModelVariantShares(
  List<AgentUsageModelSource> sources,
) {
  final tokens = <String, double>{};
  final requests = <String, int>{};
  var unspecifiedTokens = 0.0;
  var unspecifiedRequests = 0;
  var hasVariants = false;
  for (final source in sources) {
    final usage = source.usage;
    var variantTokens = 0.0;
    var variantRequests = 0;
    for (final entry in usage.variants.entries) {
      hasVariants = true;
      final value = entry.value;
      tokens.update(
        entry.key,
        (total) => total + value.totalTokens,
        ifAbsent: () => value.totalTokens.toDouble(),
      );
      requests.update(
        entry.key,
        (total) => total + value.requestCount,
        ifAbsent: () => value.requestCount,
      );
      variantTokens += value.totalTokens;
      variantRequests += value.requestCount;
    }
    final remainder = usage.totalTokens - variantTokens;
    if (remainder > 0) {
      unspecifiedTokens += remainder;
    }
    final requestRemainder = usage.requestCount - variantRequests;
    if (requestRemainder > 0) {
      unspecifiedRequests += requestRemainder;
    }
  }
  if (!hasVariants) {
    return const [];
  }
  final shares =
      [
        for (final key in tokens.keys)
          if (tokens[key]! > 0 || requests[key]! > 0)
            AgentUsageVariantShare(
              key: key,
              totalTokens: tokens[key]!,
              requestCount: requests[key]!,
            ),
      ]..sort((a, b) {
        final byTokens = b.totalTokens.compareTo(a.totalTokens);
        return byTokens != 0 ? byTokens : a.key.compareTo(b.key);
      });
  if (unspecifiedTokens > 0 || unspecifiedRequests > 0) {
    shares.add(
      AgentUsageVariantShare(
        key: agentUsageUnspecifiedVariantKey,
        totalTokens: unspecifiedTokens,
        requestCount: unspecifiedRequests,
      ),
    );
  }
  return List.unmodifiable(shares);
}
