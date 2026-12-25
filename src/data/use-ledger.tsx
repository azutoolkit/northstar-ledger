"use client";

import {
  QueryClient, QueryClientProvider, type UseQueryResult, useInfiniteQuery, useMutation, useMutationState, useQueries, useQuery, useQueryClient,
} from "@tanstack/react-query";
import { type ReactNode, createContext, useCallback, useContext, useLayoutEffect, useMemo, useRef, useState } from "react";
import { type Chart, SYSTEM_CHART } from "@/ledger/accounts";
import { type Books, type Slice, findById } from "@/ledger/books";
import { type Command, type Outcome, applyCommand, subjectOf } from "@/ledger/commands";
import type { History } from "@/ledger/history";
import { isLeavingNow } from "@/ledger/payment-runs";
import { type Result, fail, ok } from "@/ledger/result";
import { type Ref, withMore } from "@/ledger/working-set";
import { type LedgerClient, type Request, Unreachable } from "./client";
import { now } from "./clock";
import { SignedOut } from "./server";

export const BOOKS_KEY = ["books"] as const;
/** How often to look again while the server is still busy with something it was given. */
const WHILE_WORKING_MS = 1500;
const isWorking = (books: Books): boolean => books.matching === true || books.documents.some((document) => document.status === "RECEIVED") || isLeavingNow(books);
const COMMAND_KEY = ["command"] as const;
/** What the last few commands were about stays at hand, so Undo works after the list has moved on. */
const SUBJECTS_AT_HAND = 6;

const sameRef = (a: Ref, b: Ref): boolean => a.list === b.list && a.id === b.id;

export interface Problem {
  readonly message: string;
  /** Present when sending the same request again may work. */
  readonly retry?: () => void;
}

/** How far back a list goes on this page. */
export interface HistoryState {
  readonly history: History | null;
  /** The first rows are here, or none were asked for. */
  readonly hasArrived: boolean;
  readonly isLoading: boolean;
  readonly isFailed: boolean;
  /** The place of the last row that arrived, when there are more. */
  readonly end: string | undefined;
  readonly showMore: () => void;
}

interface OpenedState {
  readonly ref: Ref | null;
  readonly isLoading: boolean;
  readonly isFailed: boolean;
}

interface Ledger {
  /** The work that is open, with the history and the document this page asked for. */
  readonly books: Books | undefined;
  readonly unreachable: boolean;
  /** False for somebody who may only look. The server refuses them too. */
  readonly mayChange: boolean;
  readonly reload: () => void;
  /** Checks the command against the books on screen, shows its result at once, and sends it. */
  readonly run: (command: Command, code?: string) => Result<Outcome>;
  /** What a command would do, or why it would be refused, without doing it. */
  readonly preview: (command: Command) => Result<Outcome>;
  readonly past: HistoryState;
  readonly showPast: (history: History | null) => void;
  readonly opened: OpenedState;
  readonly open: (ref: Ref | null) => void;
  readonly search: (text: string) => Promise<Slice>;
}

const LedgerContext = createContext<Ledger | null>(null);

export function useLedger(): Ledger {
  const ledger = useContext(LedgerContext);
  if (!ledger) throw new Error("useLedger needs a LedgerProvider");
  return ledger;
}

/** The company's accounts, for what is shown without the books at hand. */
export const useChart = (): Chart => useLedger().books?.accounts ?? SYSTEM_CHART;

/** Adds a list's history to the books for as long as the screen shows it. Pass the same object while nothing changes. */
export function useHistory(history: History | null): HistoryState {
  const { past, showPast } = useLedger();
  useLayoutEffect(() => {
    showPast(history);
    return () => showPast(null);
  }, [history, showPast]);
  // Until the books hear about it, what they have is another list's.
  return past.history === history ? past : { history, hasArrived: history === null, isLoading: history !== null, isFailed: false, end: undefined, showMore: () => undefined };
}

/** Adds one document to the books for as long as its drawer is open. */
export function useOpened(list: Ref["list"], id: string | null): "ready" | "loading" | "failed" {
  const { books, opened, open } = useLedger();
  useLayoutEffect(() => {
    open(id === null ? null : { list, id });
    return () => open(null);
  }, [list, id, open]);
  if (id === null || (books && findById<{ readonly id: string }>(books[list], id))) return "ready";
  if (opened.ref?.id !== id || opened.isLoading) return "loading";
  return opened.isFailed ? "failed" : "ready";
}

/** One stable object while nothing changes: the query library compares what this answers. */
const combineOpened = (results: readonly UseQueryResult<Slice>[]) => ({
  slices: results.flatMap(({ data }) => (data ? [data] : [])),
  isLoading: results.map((result) => result.isPending),
  isFailed: results.map((result) => result.isError && !result.data),
});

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
  const [history, showPast] = useState<History | null>(null);
  const [ref, open] = useState<Ref | null>(null);
  const [subjects, setSubjects] = useState<readonly Ref[]>([]);

  const query = useQuery({
    queryKey: [...BOOKS_KEY, "now"],
    queryFn: () => client.load(actorId),
    refetchInterval: ({ state }) => (state.data && isWorking(state.data) ? WHILE_WORKING_MS : false),
  });
  const pages = useInfiniteQuery({
    queryKey: [...BOOKS_KEY, "past", history],
    queryFn: ({ pageParam }) => (history ? client.page(actorId, history, pageParam) : Promise.reject(new Error("No list was asked for"))),
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (page) => page.next,
    enabled: history !== null,
    refetchInterval: query.data && isWorking(query.data) ? WHILE_WORKING_MS : false,
  });
  const refs = useMemo(() => (ref ? [ref, ...subjects.filter((subject) => !sameRef(subject, ref))] : subjects), [ref, subjects]);
  const documents = useQueries({
    queries: refs.map((each) => ({ queryKey: [...BOOKS_KEY, "one", each.list, each.id], queryFn: () => client.open(actorId, each) })),
    combine: combineOpened,
  });

  const pending = useMutationState({
    filters: { mutationKey: COMMAND_KEY, status: "pending" },
    // Only the mutation below uses this key, and its variables are a Request.
    select: (mutation) => mutation.state.variables as Request | undefined,
  });

  // A first read still on its way is not started again by invalidating it, and would answer with what was true before.
  const readAgain = useCallback(async () => {
    await queries.cancelQueries({ queryKey: BOOKS_KEY });
    await queries.invalidateQueries({ queryKey: BOOKS_KEY });
  }, [queries]);

  // After a command everything is asked for again, and arrives piece by piece. The old books stay until all of it is
  // here: a new part next to an old one would show the command twice, or not at all. They stay for these reads only. A
  // document opened meanwhile may take longer, and by then the command has left the pile that is applied to the old books.
  const [isSettling, setIsSettling] = useState(false);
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
    onSettled: async () => {
      setIsSettling(true);
      await readAgain();
      setIsSettling(false);
    },
  });

  const latest = useMemo(() => {
    const loaded = (history && pages.data?.pages) ?? [];
    return query.data && { books: withMore(query.data, [...documents.slices, ...loaded.map((page) => page.rows)]), history, hasArrived: history === null || loaded.length > 0, end: loaded.at(-1)?.next };
  }, [query.data, documents.slices, history, pages.data]);
  const [settled, setSettled] = useState(latest);
  if (!isSettling && settled !== latest) setSettled(latest);
  const confirmed = isSettling && settled ? settled : latest;

  const books = useMemo(
    () =>
      pending.reduce<Books | undefined>((current, request) => {
        if (!current || !request) return current;
        const applied = applyCommand(current, request.command, { actorId: request.actorId, now: now() });
        return applied.ok ? applied.value.books : current;
      }, confirmed?.books),
    [confirmed, pending],
  );

  // `run` acts on the books on screen when it is called, not when it was handed out: an Undo in a toast is pressed
  // long after the drawer that offered it is gone.
  const onScreen = useRef({ books, actorId });
  useLayoutEffect(() => {
    onScreen.current = { books, actorId };
  }, [books, actorId]);

  const run = useCallback(
    (command: Command, code?: string): Result<Outcome> => {
      const { books, actorId } = onScreen.current;
      if (!books) return fail("not_found", "The books are still loading.");
      const applied = applyCommand(books, command, { actorId, now: now() });
      if (!applied.ok) return applied;
      const subject = subjectOf(command);
      if (subject) setSubjects((current) => [subject, ...current.filter((other) => !sameRef(other, subject))].slice(0, SUBJECTS_AT_HAND));
      mutate({ key: crypto.randomUUID(), actorId, command, ...(code ? { code } : {}) });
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

  const reload = useCallback(() => void readAgain(), [readAgain]);
  const search = useCallback((text: string) => client.search(actorId, text), [client, actorId]);
  const { fetchNextPage, isPending: isFirstPage, isLoadingError, isFetchNextPageError, isFetchingNextPage } = pages;
  const past = useMemo<HistoryState>(
    () => ({
      history: confirmed?.history ?? null,
      hasArrived: confirmed?.hasArrived ?? false,
      isLoading: history !== null && (isFirstPage || isFetchingNextPage),
      isFailed: isLoadingError || isFetchNextPageError,
      end: confirmed?.end,
      showMore: () => void fetchNextPage(),
    }),
    [history, confirmed, isFirstPage, isFetchingNextPage, isLoadingError, isFetchNextPageError, fetchNextPage],
  );
  const opened = useMemo<OpenedState>(
    () => ({ ref, isLoading: isSettling || (documents.isLoading[0] ?? false), isFailed: documents.isFailed[0] ?? false }),
    [ref, documents, isSettling],
  );
  const unreachable = query.isError && !query.data;
  const value = useMemo(
    () => ({ books, unreachable, mayChange, reload, run, preview, past, showPast, opened, open, search }),
    [books, unreachable, mayChange, reload, run, preview, past, opened, search],
  );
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
