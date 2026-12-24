"use client";

import { type ReactNode, createContext, useContext, useEffect, useId, useLayoutEffect, useState } from "react";

export interface Action {
  readonly id: string;
  readonly label: string;
  /** A single key, as `KeyboardEvent.key` names it. */
  readonly shortcut?: string;
  readonly group: "Here" | "Go to" | "Settings";
  /** False when there is nothing to act on; the palette then leaves the action out. */
  readonly isReady?: () => boolean;
  readonly run: () => void;
}

/**
 * What can be done right now. Screens offer actions while they are on show; shortcuts, the command palette and the
 * shortcut sheet all read this one list, so they cannot disagree.
 */
class ActionRegistry {
  private readonly offers = new Map<string, readonly Action[]>();

  offer(owner: string, actions: readonly Action[]): () => void {
    // Re-inserted at the end: what was offered last (an open drawer) wins over what is underneath.
    this.offers.delete(owner);
    this.offers.set(owner, actions);
    return () => void this.offers.delete(owner);
  }

  current(): readonly Action[] {
    const byId = new Map<string, Action>();
    for (const actions of this.offers.values()) for (const action of actions) byId.set(action.id, action);
    return [...byId.values()];
  }
}

const RegistryContext = createContext<ActionRegistry | null>(null);

export function useActionRegistry(): ActionRegistry {
  const registry = useContext(RegistryContext);
  if (!registry) throw new Error("Actions need an ActionProvider");
  return registry;
}

/** Offers actions while the calling component is mounted. Memoize the list. */
export function useActions(actions: readonly Action[]): void {
  const registry = useActionRegistry();
  const owner = useId();
  // Before the paint: a key must never reach the actions of a screen that is no longer the one on show.
  useLayoutEffect(() => registry.offer(owner, actions), [registry, owner, actions]);
}

const isTyping = (target: EventTarget | null): boolean =>
  target instanceof HTMLElement && (target.isContentEditable || target.matches("input:not([type=checkbox], [type=radio]), textarea, select"));

export function ActionProvider({ children }: { readonly children: ReactNode }) {
  const [registry] = useState(() => new ActionRegistry());
  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.altKey || isTyping(event.target)) return;
      const key = event.key.toLowerCase();
      const action = registry.current().findLast((candidate) => candidate.shortcut?.toLowerCase() === key);
      if (!action) return;
      event.preventDefault();
      if (!event.repeat || key === "j" || key === "k") action.run();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [registry]);
  return <RegistryContext.Provider value={registry}>{children}</RegistryContext.Provider>;
}
