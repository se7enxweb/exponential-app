// SPDX-License-Identifier: GPL-2.0-or-later
// Leaving the editor after a discard (owner report 2026-12-17: the app stayed in the editor).

/** What leaveEditor needs of react-router's navigate. */
export type Navigate = { (delta: number): void; (to: string, options: { replace: boolean }): void };

/**
 * Back to where the user came from, or to My drafts when the editor was the first page of this tab (opened from a
 * link or reloaded): going back there would leave the app, or do nothing.
 */
export function leaveEditor(navigate: Navigate, historyState: unknown = window.history.state): void {
  const idx = (historyState as { idx?: unknown } | null)?.idx;
  if (typeof idx === 'number' && idx > 0) navigate(-1);
  else navigate('/edit/drafts', { replace: true });
}
