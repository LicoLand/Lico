# Conversation presentation bindings

Updated: 2026-12-16

[Architecture](README.md) · [Canonical events](CONVERSATION-DOMAIN.md) · [Native transport](CLIENT-NATIVE-INTERACTION.md)

`ConversationBinding` exposes separate projection sources for the selected
conversation, native catalog, canonical events, persistent turns, composer,
attachments, activity, notifications and archive. A renderer reads the current
snapshot and subscribes to updates. It sends semantic intents through the binding
instead of invoking a process or reading a store.

`ConversationProjectionProducer` maps application state into these projections.
The composition layer translates intents into application operations. The
native port owns serialization and correlation of requests, events and errors.

Canonical history and live turns have separate owners. The desktop merges them
for display using stable message identities. The submitted user message belongs
to its canonical event; transient turn frames must not duplicate it. Losing a
stream observer is not a terminal result. Only a native terminal transition
settles a turn.

To inspect the implementation, start with `apps/desktop/lib/src/presentation/conversation/`,
`apps/desktop/lib/src/projections/conversation/` and
`apps/desktop/lib/src/composition/features/conversation/`.
