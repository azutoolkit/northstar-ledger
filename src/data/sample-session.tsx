"use client";

import { type ReactNode, createContext, useCallback, useContext, useMemo, useSyncExternalStore } from "react";
import type { Person } from "@/ledger/books";
import type { SampleClient } from "./client";
import { HttpLedgerClient } from "./http-client";
import { MockLedgerClient } from "./mock-client";
import { SampleTokens } from "./sample-tokens";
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

// Read when a request is made, because this module also loads on the server.
const store = {
  getItem: (key: string) => localStorage.getItem(key),
  setItem: (key: string, value: string) => localStorage.setItem(key, value),
  removeItem: (key: string) => localStorage.removeItem(key),
};
const reachable = () => sessionStorage.getItem(OUTAGE_KEY) !== "on";

function serverClient(): SampleClient {
  const send: typeof fetch = (...request) => fetch(...request);
  const tokens = new SampleTokens(store, send);
  const http = new HttpLedgerClient({ token: (id, fresh) => tokens.of(id, fresh), fetch: send, reachable });
  return { work: http.work, load: (readerId) => http.load(readerId), execute: (request) => http.execute(request), reset: () => tokens.forget() };
}

/** `next.config.ts` sets this when it is told where the server is. Without one, the browser keeps the books. */
export const ON_SERVER = process.env.NEXT_PUBLIC_BOOKS === "server";
const client = ON_SERVER ? serverClient() : new MockLedgerClient({ store, latency: () => 280 + Math.random() * 240, reachable });

interface SampleSession {
  readonly actor: Person;
  readonly humans: readonly Person[];
  readonly outage: boolean;
  readonly client: SampleClient;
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
