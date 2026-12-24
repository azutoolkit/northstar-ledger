"use client";

import { useCallback, useEffect, useMemo, useRef } from "react";
import type { Action } from "@/features/command/actions";

/** Moves real focus through a list, so the highlighted row, the keyboard and a screen reader agree on where you are. */
export function useRowFocus(ids: readonly string[], onMove?: (id: string) => void) {
  const rows = useRef(new Map<string, HTMLElement>());
  const last = useRef<{ id: string; index: number } | null>(null);
  // A closing drawer calls `restore` as it was when the drawer was open; the list may have changed since.
  const latestIds = useRef(ids);
  useEffect(() => {
    latestIds.current = ids;
  }, [ids]);

  const register = useCallback(
    (id: string) => (element: HTMLElement | null) => {
      if (element) rows.current.set(id, element);
      else rows.current.delete(id);
    },
    [],
  );

  const remember = useCallback((id: string) => void (last.current = { id, index: ids.indexOf(id) }), [ids]);

  const focus = useCallback((id: string | undefined) => {
    if (id) rows.current.get(id)?.focus();
  }, []);

  /** The row that has focus now. Decisions act on this one only, never on a guess. */
  const focused = useCallback((): string | undefined => {
    for (const [id, element] of rows.current) if (element === document.activeElement) return id;
    return undefined;
  }, []);

  /** Back to the row you were on or, when it has left the list, to the one that took its place. */
  const restore = useCallback(() => {
    const { id, index } = last.current ?? { id: "", index: 0 };
    const current = latestIds.current;
    focus(current.includes(id) ? id : current[Math.min(index, current.length - 1)]);
  }, [focus]);

  const move = useCallback(
    (step: 1 | -1) => {
      const current = last.current ? ids.indexOf(last.current.id) : -1;
      const index = last.current && current === -1 ? last.current.index : current === -1 ? (step === 1 ? 0 : ids.length - 1) : current + step;
      const next = ids[Math.min(Math.max(index, 0), ids.length - 1)];
      if (!next) return;
      remember(next);
      if (onMove) onMove(next);
      else focus(next);
    },
    [ids, onMove, focus, remember],
  );

  const actions = useMemo<readonly Action[]>(
    () => [
      { id: "row-next", label: "Next", shortcut: "J", group: "Here", run: () => move(1) },
      { id: "row-previous", label: "Previous", shortcut: "K", group: "Here", run: () => move(-1) },
    ],
    [move],
  );

  return { register, remember, restore, focused, actions };
}
