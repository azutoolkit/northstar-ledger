"use client";

import { QueryClient, QueryClientProvider, useMutation, useMutationState, useQuery, useQueryClient } from "@tanstack/react-query";
import { type ReactNode, createContext, useCallback, useContext, useLayoutEffect, useMemo, useRef, useState } from "react";
import type { Books } from "@/ledger/books";
import { type Command, type Outcome, applyCommand } from "@/ledger/commands";
import { type Result, fail, ok } from "@/ledger/result";
import { type LedgerClient, type Request, Unreachable } from "./client";
import { now } from "./clock";
import { SignedOut } from "./server";

export const BOOKS_KEY = ["books"] as const;
/** How often to look again while the server is still busy with something it was given. */
const WHILE_WORKING_MS = 1500;
const isWorking = ({ documents, matching }: Books): boolean => matching === true || documents.some((document) => document.status === "RECEIVED");
const COMMAND_KEY = ["command"] as const;

export interface Problem {
  readonly message: string;
  /** Present when sending the same request again may work. */
  readonly retry?: () => void;
}

interface Ledger {
  readonly books: Books | undefined;
  readonly unreachable: boolean;
  /** False for somebody who may only look. The server refuses them too. */
  readonly mayChange: boolean;
  readonly reload: () => void;
  /** Checks the command against the books on screen, shows its result at once, and sends it. */
  readonly run: (command: Command) => Result<Outcome>;
  /** What a command would do, or why it would be refused, without doing it. */
  readonly preview: (command: Command) => Result<Outcome>;
}

const LedgerContext = createContext<Ledger | null>(null);

export function useLedger(): Ledger {
  const ledger = useContext(LedgerContext);
  if (!ledger) throw new Error("useLedger needs a LedgerProvider");
  return ledger;
}

interface LedgerProviderProps {
  readonly client: LedgerClient;
  readonly actorId: string;
  readonly mayChange: boolean;
  readonly onProblem: (problem: Problem) => void;
  readonly children: ReactNode;
}

/**
 * What is on screen is the confirmed books with every unconfirmed command applied on top. There is nothing to roll
 * back when one fails: it leaves the pile and the screen follows. A command that is confirmed while still in the pile
 * changes nothing, because its revision no longer matches.
 */
function LedgerState({ client, actorId, mayChange, onProblem, children }: LedgerProviderProps) {
  const queries = useQueryClient();
  const query = useQuery({
    queryKey: BOOKS_KEY,
    queryFn: () => client.load(actorId),
    refetchInterval: ({ state }) => (state.data && isWorking(state.data) ? WHILE_WORKING_MS : false),
  });
  const pending = useMutationState({
    filters: { mutationKey: COMMAND_KEY, status: "pending" },
    // Only the mutation below uses this key, and its variables are a Request.
    select: (mutation) => mutation.state.variables as Request | undefined,
  });

  const { mutate } = useMutation({
    mutationKey: COMMAND_KEY,
    scope: { id: "ledger" },
    mutationFn: (request: Request) => client.execute(request),
    onError: (error, request) => {
      if (error instanceof SignedOut) return;
      onProblem({
        message: error instanceof Unreachable ? "That was not saved. The ledger could not be reached." : error.message,
        ...(error instanceof Unreachable ? { retry: () => mutate(request) } : {}),
      });
    },
    // Awaited, so a command stays in the pile until the books that include it have arrived.
    onSettled: () => queries.invalidateQueries({ queryKey: BOOKS_KEY }),
  });

  const books = useMemo(
    () =>
      pending.reduce<Books | undefined>((current, request) => {
        if (!current || !request) return current;
        const applied = applyCommand(current, request.command, { actorId: request.actorId, now: now() });
        return applied.ok ? applied.value.books : current;
      }, query.data),
    [query.data, pending],
  );

  // `run` acts on the books on screen when it is called, not when it was handed out: an Undo in a toast is pressed
  // long after the drawer that offered it is gone.
  const onScreen = useRef({ books, actorId });
  useLayoutEffect(() => {
    onScreen.current = { books, actorId };
  }, [books, actorId]);

  const run = useCallback(
    (command: Command): Result<Outcome> => {
      const { books, actorId } = onScreen.current;
      if (!books) return fail("not_found", "The books are still loading.");
      const applied = applyCommand(books, command, { actorId, now: now() });
      if (!applied.ok) return applied;
      mutate({ key: crypto.randomUUID(), actorId, command });
      return ok(applied.value.outcome);
    },
    [mutate],
  );

  const preview = useCallback(
    (command: Command): Result<Outcome> => {
      if (!books) return fail("not_found", "The books are still loading.");
      const applied = applyCommand(books, command, { actorId, now: now() });
      return applied.ok ? ok(applied.value.outcome) : applied;
    },
    [books, actorId],
  );

  const { refetch } = query;
  const reload = useCallback(() => void refetch(), [refetch]);
  const unreachable = query.isError && !query.data;
  const value = useMemo(() => ({ books, unreachable, mayChange, reload, run, preview }), [books, unreachable, mayChange, reload, run, preview]);
  return <LedgerContext.Provider value={value}>{children}</LedgerContext.Provider>;
}

export function LedgerProvider(props: LedgerProviderProps) {
  const [queries] = useState(
    () => new QueryClient({ defaultOptions: { queries: { retry: false, networkMode: "always" }, mutations: { networkMode: "always" } } }),
  );
  return (
    <QueryClientProvider client={queries}>
      <LedgerState {...props} />
    </QueryClientProvider>
  );
}
