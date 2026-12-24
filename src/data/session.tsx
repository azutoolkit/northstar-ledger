"use client";

import { type ReactNode, createContext, useCallback, useContext, useEffect, useMemo, useState, useSyncExternalStore } from "react";
import type { Person } from "@/ledger/books";
import { type SessionShown, SignedOut, accounts } from "./accounts";
import type { SampleClient } from "./client";
import { NOW, followServer, standStill } from "./clock";
import { HttpLedgerClient } from "./http-client";
import { MockLedgerClient } from "./mock-client";
import { PEOPLE } from "./seed";

/** Settings that exist only in a sample: who you play, and whether the service answers. */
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

const players: readonly Person[] = PEOPLE.filter((person) => person.kind === "human");
const [owner] = PEOPLE;

// Read when a request is made, because this module also loads on the server.
const store = {
  getItem: (key: string) => localStorage.getItem(key),
  setItem: (key: string, value: string) => localStorage.setItem(key, value),
  removeItem: (key: string) => localStorage.removeItem(key),
};
const reachable = () => sessionStorage.getItem(OUTAGE_KEY) !== "on";

/** `NEXT_PUBLIC_BOOKS=server` when building, or `NORTHSTAR_API_URL` with `next dev`. Without either, the browser keeps the books. */
export const ON_SERVER = process.env.NEXT_PUBLIC_BOOKS === "server";

const signedOut = new Set<() => void>();
const client: SampleClient = ON_SERVER
  ? Object.assign(
      new HttpLedgerClient({ fetch: (...request) => fetch(...request), reachable, onSignedOut: () => signedOut.forEach((listener) => listener()) }),
      { reset: accounts.startSample },
    )
  : new MockLedgerClient({ store, latency: () => 280 + Math.random() * 240, reachable });

export interface Session {
  readonly actor: Person;
  readonly company: string;
  /** Present in a made-up company, where one visitor plays everybody. */
  readonly sample?: {
    readonly players: readonly Person[];
    readonly actAs: (id: string) => void;
    readonly outage: boolean;
    readonly setOutage: (outage: boolean) => void;
    readonly reset: () => Promise<void>;
  };
  readonly twoStep: boolean;
  readonly client: SampleClient;
  /** Asks the server again who is signed in. */
  readonly refresh: () => void;
}

const SessionContext = createContext<Session | null>(null);

export function useSession(): Session {
  const session = useContext(SessionContext);
  if (!session) throw new Error("useSession needs a SessionProvider");
  return session;
}

const IN_BROWSER: SessionShown = { person: owner, company: "", sample: true, twoStep: false, now: NOW };

type Knowing = { readonly state: "asking" | "out" | "unreachable" } | { readonly state: "in"; readonly shown: SessionShown };

interface SessionProviderProps {
  /** Shown until it is known who is here. */
  readonly waiting: ReactNode;
  readonly unreachable: (again: () => void) => ReactNode;
  readonly onSignedOut: () => void;
  readonly children: ReactNode;
}

export function SessionProvider({ waiting, unreachable, onSignedOut, children }: SessionProviderProps) {
  const [knowing, setKnowing] = useState<Knowing>(ON_SERVER ? { state: "asking" } : { state: "in", shown: IN_BROWSER });

  const refresh = useCallback(() => {
    if (!ON_SERVER) return;
    accounts.session().then(
      (shown) => {
        if (shown.sample) standStill();
        else followServer(shown.now);
        setKnowing((before) => {
          // Somebody else signed in from another tab. A new page leaves nothing of the first on screen or in memory.
          if (before.state === "in" && before.shown.person.id !== shown.person.id) location.reload();
          return { state: "in", shown };
        });
      },
      (error: unknown) => setKnowing((before) => (error instanceof SignedOut ? { state: "out" } : before.state === "in" ? before : { state: "unreachable" })),
    );
  }, []);

  useEffect(() => {
    refresh();
    signedOut.add(refresh);
    return () => void signedOut.delete(refresh);
  }, [refresh]);

  // Back, after signing out, would show the page as the browser kept it, books and all.
  useEffect(() => {
    const onShow = (event: PageTransitionEvent) => {
      if (ON_SERVER && event.persisted) location.reload();
    };
    window.addEventListener("pageshow", onShow);
    return () => window.removeEventListener("pageshow", onShow);
  }, []);

  const isOut = knowing.state === "out";
  useEffect(() => {
    if (isOut) onSignedOut();
  }, [isOut, onSignedOut]);

  if (knowing.state === "unreachable") return unreachable(refresh);
  if (knowing.state !== "in") return waiting;
  return (
    <Known shown={knowing.shown} refresh={refresh}>
      {children}
    </Known>
  );
}

function Known({ shown, refresh, children }: { readonly shown: SessionShown; readonly refresh: () => void; readonly children: ReactNode }) {
  const playing = useSyncExternalStore(subscribe, () => localStorage.getItem(ACTOR_KEY) ?? owner.id, () => owner.id);
  const outage = useSyncExternalStore(subscribe, () => sessionStorage.getItem(OUTAGE_KEY) === "on", () => false);
  const actAs = useCallback((id: string) => save(localStorage, ACTOR_KEY, id), []);
  const setOutage = useCallback((on: boolean) => save(sessionStorage, OUTAGE_KEY, on ? "on" : "off"), []);
  const session = useMemo<Session>(() => {
    const { person, company, sample, twoStep } = shown;
    if (!sample) return { actor: person, company, twoStep, client, refresh };
    const actor = players.find(({ id }) => id === playing) ?? owner;
    return { actor, company, twoStep, client, refresh, sample: { players, actAs, outage, setOutage, reset: () => client.reset() } };
  }, [shown, playing, outage, actAs, setOutage, refresh]);
  return <SessionContext.Provider value={session}>{children}</SessionContext.Provider>;
}
