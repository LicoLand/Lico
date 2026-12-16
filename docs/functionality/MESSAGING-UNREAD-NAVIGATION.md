# Messaging unread navigation

| Relationship | Authority |
| --- | --- |
| Product scope | [Client functionality](CLIENT-DESKTOP.md) |
| Visual language | [Design system](DESIGN-SYSTEM.md) |
| Behavior-state coverage | [UI interaction state machine](UI-INTERACTIONS.md) |
| Row rendering and read cursors | `frontend/features/agents/ui/messaging/` |

This document owns the interaction contract for unread conversations in the
messaging contact list. It describes what a click on a contact row does when
that contact has unread messages, in what order sessions are visited, and when
a conversation counts as read.

## Terms

- **Contact**: one row in the messaging list that represents an agent product
  (merged targets share one row). Canonical group rows are conversations, not
  contacts; they keep their own single-conversation behavior.
- **Engaged**: the user has sent a message from LicoUp to this exact Agent
  session, group or persona. Discovering, previewing, restoring or opening
  history does not engage it. A different session with the same Agent is
  independent, even when an external CLI or IDE keeps adding messages.
- **Unread**: `max(0, total - seen)` for an engaged conversation. No cursor
  means zero unread, regardless of activity time. A stored cursor of zero
  is different: it identifies an engaged conversation.
- **Unread session**: a contact's session with unread count greater than zero.
  Sub-agent threads never count separately; they belong to their parent
  conversation.

## Row badge

A contact's badge sums the unread deltas of its engaged sessions. Working
and approval indicators take priority, but a finished turn does not hide
unread replies. Groups and personas each have one event-count cursor.

## Click contract

Clicking a contact row resolves its sessions in most-recent-first order and
opens the **first session that still has unread messages**. Opening marks that
session read: its cursor advances to the current count and its contribution to
the badge clears.

Because the just-opened session is already read, the next click on the same
row finds the **next most recent session that still has unread** and opens it.
Each additional click repeats this: the row always leads to the newest
remaining unread session. No explicit cycle index is kept — the ordering is
recomputed at click time, so a session that regains unread (a new message
arrives) is picked up again by the same rule.

When no session of the contact has unread left, the click falls back to the
default behavior: it opens the contact's most recent conversation (or the new
conversation draft when none exists). This is the terminal state of the cycle —
"until all messages are read" is reached when the fallback runs.

The same contract applies to the collapsed avatar-column presentation.

## Read semantics

- A direct send anchors the cursor just after the user's prompt. A new
  session binds when its native ID arrives, even if the user has already
  left. Native totals include messages outside the loaded page. Transient
  lifecycle and mirrored terminal events are not extra chat bubbles.
- A successful canonical post anchors at the user's event, including any
  membership changes before it. Background group dispatch does not engage
  the specialists' separate native histories.
- While the exact dialog is visible in Agents its cursor follows the total.
  Leaving for another chat, Monitoring or Settings freezes that cursor.
  Returning to an engaged dialog marks it read without a scroll requirement.
- The "still open" mark follows the **actually selected session**, not the
  contact's newest session. An older session open in the pane does not clear
  the unread state of newer sessions that were never opened.
- Switching away does not mark the previously open conversation "unread";
  cursors only move forward.
- `messaging-unread-cursors.json` uses `schemaVersion: 3`. Versions 1 and
  2 included passively discovered history, so migration resets just the
  cursor map to `{}`. It never changes the conversation history. A fresh
  installation does not seed cursors from the contact list.

## Boundaries

- Unread bookkeeping covers sessions present in the loaded catalog page.
  Sessions outside the loaded page cannot badge and are not visited by the
  cycle until the catalog loads them.
- Group conversation rows keep the existing single-conversation semantics:
  click opens the group and marks it read; there is nothing to cycle.
- Read cursors are local durable state. They are not synchronized to other
  devices and are not an agent-visible read receipt.
