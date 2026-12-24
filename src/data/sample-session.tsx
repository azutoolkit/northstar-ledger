"use client";

import { type ReactNode, createContext, useCallback, useContext, useMemo, useSyncExternalStore } from "react";
import type { Person } from "@/ledger/books";
import { MockLedgerClient } from "./mock-client";
import { PEOPLE } from "./seed";

/** Settings that exist only because the data is a sample: who you are, and whether the service answers. */
const ACTOR_KEY = "northstar:actor";
const OUTAGE_KEY = "northstar:outage";

const listeners = new Set<() => void>();
const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => void listeners.delete(listener);
};
const save = (storage: Storage, key: string, value: string) => {
  storage.setItem(key, value);
  for (const listener of listeners) listener();
};

const humans: readonly Person[] = PEOPLE.filter((person) => person.kind === "human");
const [owner] = PEOPLE;

const client = new MockLedgerClient({
  // Read when a request is made, because this module also loads on the server.
  store: {
    getItem: (key) => localStorage.getItem(key),
    setItem: (key, value) => localStorage.setItem(key, value),
    removeItem: (key) => localStorage.removeItem(key),
  },
  latency: () => 280 + Math.random() * 240,
  reachable: () => sessionStorage.getItem(OUTAGE_KEY) !== "on",
});

interface SampleSession {
  readonly actor: Person;
  readonly humans: readonly Person[];
  readonly outage: boolean;
  readonly client: MockLedgerClient;
  readonly actAs: (id: string) => void;
  readonly setOutage: (outage: boolean) => void;
}

const SessionContext = createContext<SampleSession | null>(null);

export function useSampleSession(): SampleSession {
  const session = useContext(SessionContext);
  if (!session) throw new Error("useSampleSession needs a SampleSessionProvider");
  return session;
}

export function SampleSessionProvider({ children }: { readonly children: ReactNode }) {
  const actorId = useSyncExternalStore(subscribe, () => localStorage.getItem(ACTOR_KEY) ?? owner.id, () => owner.id);
  const outage = useSyncExternalStore(subscribe, () => sessionStorage.getItem(OUTAGE_KEY) === "on", () => false);
  const actAs = useCallback((id: string) => save(localStorage, ACTOR_KEY, id), []);
  const setOutage = useCallback((on: boolean) => save(sessionStorage, OUTAGE_KEY, on ? "on" : "off"), []);
  const actor = humans.find((person) => person.id === actorId) ?? owner;
  const value = useMemo(() => ({ actor, humans, outage, client, actAs, setOutage }), [actor, outage, actAs, setOutage]);
  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>;
}
