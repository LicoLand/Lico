import 'package:licoup/src/contracts/generated/client_state.g.dart';

/// Optional governed `client-state` RPC bridge for syncing appearance
/// preferences and appearance variable descriptions between Desktop UI and
/// Agents operating through `lico` CLI/RPC/MCP.
abstract interface class AppearanceStateSyncPort {
  Future<ClientStateGetResult> get(ClientStateGetRequest request);

  Future<ClientStateSetResult> set(ClientStateSetRequest request);
}
