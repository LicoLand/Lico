# UI interaction state machine

| Version | Entry |
| --- | --- |
| Normative | English (this document) |
| Localization | [简体中文](UI-INTERACTIONS.zh-CN.md) |

[UI-INTERACTIONS.json](UI-INTERACTIONS.json) is the behavior contract: what a
person sees, what they can do there, and what should be visible afterwards.
It contains no Flutter keys, controller names, RPC methods, or backend states.
A Flutter adapter
maps that contract to current controls and rendered content. Refactoring changes
the adapter; intentional product behavior changes require reviewing the model.

A selected navigation button alone does not prove success. The expected page
content must be visible. For example, returning from a group to the parent list
changes the left list while keeping the group on the right. Leaving for Settings
and returning preserves the group, list, and member-panel context.
Opening a group starts with its member panel collapsed; the ellipsis menu
provides the explicit expand action.

## Local verification

Run `npm run client:test` from the repository root for the desktop Flutter
tests. The state machine below describes the intended interactions. A passing
desktop suite does not establish exhaustive transition coverage or device
frame timings.

## What is covered

The model covers primary navigation in both layouts, compact menus, desktop
app windows opened from the dock, dock-icon reselect, the quick switcher
(open, dismiss, and choosing an app), chat-sidebar collapse to the avatar
rail and expand back, all settings index entries, and a populated dashboard
journey connecting group conversations, parent lists, native-conversation
selection, search input/results, creation-dialog cancellation,
group-menu cancellation, settings/features, refresh, and scrolling in both
directions. The nonmodal group menu also allows the visible surrounding
navigation, list, search, roster, and scroll actions in that same state.
Messages must actually move when scrolling, unless already at the requested end.
Synthetic groups provide a long transcript and an empty peer conversation.

The model declares expected transitions; it does not prove that every product operation or sequence has been tested. Record any visible controls not mapped to a transition.

Known remaining areas include other conversation rows and native-session
selection, message actions/execution detail, member mentions and assistant
configuration, successful data-editing commands, file pickers, feature-specific
forms, and desktop dock reordering, folder management, and sidebar-resize
drags. These are
visible coverage gaps, not silently accepted transitions. Add their expected user behavior to the
model and map their controls in the adapter; do not infer expected destinations
from controller state or make an unexpected result pass by changing the oracle.

No new CI gate, device matrix, backend tracing service, or test dependency is
introduced. [Verification scope](../../CONTRIBUTING.md#verification-scope) applies.

## Recording results

For each exercised action, record the observed state, expected and actual
result, and any transitions not tested. Record the seed and action sequence
for randomized exploration. Widget tests use virtual time; measure response
and frame timings on a real engine and leave missing samples unreported.

## Implementation map

| Responsibility | File |
| --- | --- |
| Product states, actions, expected destinations | [UI-INTERACTIONS.json](UI-INTERACTIONS.json) |
