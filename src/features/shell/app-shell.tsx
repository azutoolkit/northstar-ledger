"use client";

import { ChevronsUpDown, Search } from "lucide-react";
import { MotionConfig, motion } from "motion/react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { SessionProvider, useSession } from "@/data/session";
import { LedgerProvider, type Problem, useLedger } from "@/data/use-ledger";
import { type Action, ActionProvider, useActions } from "@/features/command/actions";
import { CommandPalette } from "@/features/command/command-palette";
import { ShortcutSheet } from "@/features/command/shortcut-sheet";
import { NEW_INVOICE } from "@/features/invoices/use-invoice-draft";
import { unmatchedLines } from "@/ledger/bank";
import { decisionsWaiting } from "@/features/queue/groups";
import { Button, IconButton } from "@/ui/button";
import { cx } from "@/ui/cx";
import { Mark } from "@/ui/mark";
import { SPRING } from "@/ui/motion";
import { Popover } from "@/ui/popover";
import { EmptyState, SkeletonRows } from "@/ui/states";
import { useCommandKey } from "@/ui/use-command-key";
import { useTheme } from "@/ui/theme";
import { ToastProvider, useToasts } from "@/ui/toast";
import { AccountMenu } from "./account-menu";
import { PLACES, PLACES_IN_BAR, PLACE_GROUPS, isAt } from "./places";

/** A new page, so nothing of these books stays in memory. */
const toSignIn = () => {
  const page = location.pathname + location.search;
  // Nobody asks for "/" itself: it is what the bare address of the site opens.
  location.replace(page === "/" ? "/sign-in" : `/sign-in?next=${encodeURIComponent(page)}`);
};

const waiting = (
  <div className="mx-auto max-w-3xl px-7 pt-24">
    <SkeletonRows label="Loading your books" />
  </div>
);

const unreachable = (again: () => void) => (
  <main className="pt-24">
    <EmptyState heading="h1" title="The ledger could not be reached" action={<Button onClick={again}>Try again</Button>}>
      Nothing was lost.
    </EmptyState>
  </main>
);

export function AppShell({ children }: { readonly children: ReactNode }) {
  return (
    <MotionConfig reducedMotion="user">
      <SessionProvider waiting={waiting} unreachable={unreachable} onSignedOut={toSignIn}>
        <ToastProvider>
          <ActionProvider>
            <ConnectedLedger>
              <Frame>{children}</Frame>
            </ConnectedLedger>
          </ActionProvider>
        </ToastProvider>
      </SessionProvider>
    </MotionConfig>
  );
}

function ConnectedLedger({ children }: { readonly children: ReactNode }) {
  const { client, actor } = useSession();
  const { show } = useToasts();
  const onProblem = useCallback(
    ({ message, retry }: Problem) => show({ text: message, tone: "problem", ...(retry ? { action: { label: "Try again", run: retry } } : {}) }),
    [show],
  );
  return (
    <LedgerProvider client={client} actorId={actor.id} mayChange={actor.access !== "VIEWER"} onProblem={onProblem}>
      {children}
    </LedgerProvider>
  );
}

type Overlay = "palette" | "shortcuts" | null;

function Frame({ children }: { readonly children: ReactNode }) {
  const router = useRouter();
  const { mayChange } = useLedger();
  const { latest, dismiss } = useToasts();
  const [, setTheme] = useTheme();
  const [overlay, setOverlay] = useState<Overlay>(null);
  const cameFrom = useRef<HTMLElement | null>(null);

  const show = useCallback((next: Overlay) => {
    cameFrom.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    setOverlay(next);
  }, []);
  const close = useCallback(() => setOverlay(null), []);
  const returnFocus = useCallback(() => cameFrom.current?.focus(), []);

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key.toLowerCase() !== "k" || !(event.metaKey || event.ctrlKey)) return;
      event.preventDefault();
      if (overlay) close();
      else show("palette");
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [overlay, close, show]);

  const actions = useMemo<readonly Action[]>(
    () => [
      ...PLACES.map(({ href, label, shortcut }): Action => ({ id: `go-${label}`, label, shortcut, group: "Go to", run: () => router.push(href) })),
      ...(mayChange ? [{ id: "new-invoice", label: "New invoice", shortcut: "N", group: "Go to", run: () => router.push(`/invoices?invoice=${NEW_INVOICE}`) } satisfies Action] : []),
      { id: "theme", label: "Switch theme", group: "Settings", run: () => setTheme(document.documentElement.dataset.theme === "dark" ? "light" : "dark") },
      { id: "shortcuts", label: "Keyboard shortcuts", shortcut: "?", group: "Settings", run: () => show("shortcuts") },
    ],
    [router, mayChange, setTheme, show],
  );
  useActions(actions);

  const undo = latest?.action?.shortcut ? latest.action : undefined;
  const undoActions = useMemo<readonly Action[]>(
    () => (undo ? [{ id: "undo", label: "Undo the last decision", shortcut: "Z", group: "Here", run: () => { dismiss(); undo.run(); } }] : []),
    [undo, dismiss],
  );
  useActions(undoActions);

  // A message about one screen does not follow you to the next.
  const pathname = usePathname();
  useEffect(() => dismiss, [pathname, dismiss]);

  return (
    <div className="min-h-dvh md:pl-56 print:pl-0">
      <a href="#main" className="sr-only z-50 rounded-lg bg-raised px-3 py-2 focus:not-sr-only focus:fixed focus:top-3 focus:left-3">
        Skip to content
      </a>
      <Sidebar onSearch={() => show("palette")} />
      <TopBar onSearch={() => show("palette")} />
      <main id="main" tabIndex={-1} className="outline-none">
        {children}
      </main>
      <TabBar />
      <CommandPalette open={overlay === "palette"} onClose={close} returnFocus={returnFocus} />
      <ShortcutSheet open={overlay === "shortcuts"} onClose={close} returnFocus={returnFocus} />
    </div>
  );
}

/** How much waits for a person, by screen. */
function useWaitingCounts(): Readonly<Record<string, number>> {
  const { books } = useLedger();
  const { actor } = useSession();
  return useMemo(() => (books ? { "/": decisionsWaiting(books, actor.id), "/bank": unmatchedLines(books).length } : {}), [books, actor.id]);
}

function Sidebar({ onSearch }: { readonly onSearch: () => void }) {
  const pathname = usePathname();
  const counts = useWaitingCounts();
  const { actor, company, sample } = useSession();
  const commandKey = useCommandKey();
  return (
    <aside className="fixed inset-y-0 left-0 hidden w-56 flex-col border-r px-3 pt-5 pb-3 md:flex print:hidden">
      <p className="flex items-center gap-2 px-2.5 text-base font-semibold tracking-tight">
        <Mark />
        Northstar
      </p>
      <button type="button" onClick={onSearch} className="mt-6 flex h-9 shrink-0 items-center gap-2.5 rounded-lg px-2.5 text-muted transition hover:bg-hover hover:text-ink">
        <Search aria-hidden className="size-4" />
        Search
        <span aria-hidden className="ml-auto text-xs">{commandKey}K</span>
      </button>
      {/* It scrolls in a low window. The padding leaves room for the outline of what has focus. */}
      <nav aria-label="Main" className="-mx-1 mt-1 min-h-0 flex-1 space-y-4 overflow-y-auto px-1 py-0.5">
        {PLACE_GROUPS.map((places) => (
          <div key={places[0]?.href} className="space-y-0.5">
            {places.map(({ href, label, icon: Icon }) => {
              const isHere = isAt(pathname, href);
              const waiting = counts[href] ?? 0;
              return (
                <Link
                  key={href}
                  href={href}
                  aria-current={isHere ? "page" : undefined}
                  className={cx("relative flex h-9 items-center gap-2.5 rounded-lg px-2.5 transition hover:text-ink", isHere ? "font-medium text-ink" : "text-muted hover:bg-hover")}
                >
                  {isHere && <motion.span layoutId="here" aria-hidden className="absolute inset-0 rounded-lg bg-selected" transition={SPRING} />}
                  <Icon aria-hidden className="relative size-4" />
                  <span className="relative">{label}</span>
                  {waiting > 0 && (
                    <span className="figures relative ml-auto text-muted">
                      {waiting}
                      <span className="sr-only"> waiting</span>
                    </span>
                  )}
                </Link>
              );
            })}
          </div>
        ))}
      </nav>
      <div className="pt-2">
        <Popover
          label={sample ? "Sample data settings" : "Your account"}
          side="top"
          trigger={
            <button type="button" className="flex w-full items-center justify-between rounded-lg px-2.5 py-2 text-left transition hover:bg-hover">
              <span>
                <span className="block font-medium">{actor.name}</span>
                <span className="block truncate text-muted">{sample ? "Sample data" : company}</span>
              </span>
              <ChevronsUpDown aria-hidden className="size-4 text-muted" />
            </button>
          }
        >
          {(close) => <AccountMenu onDone={close} />}
        </Popover>
      </div>
    </aside>
  );
}

const tabStyle = "relative flex flex-1 flex-col items-center gap-1 rounded-lg py-2 text-xs transition active:bg-selected";

function TabBar() {
  const pathname = usePathname();
  const counts = useWaitingCounts();
  return (
    <nav aria-label="Main" className="fixed inset-x-0 bottom-0 z-30 flex border-t bg-surface px-1 pt-1 pb-[max(0.25rem,env(safe-area-inset-bottom))] md:hidden print:hidden">
      {PLACES_IN_BAR.map(({ href, label, icon: Icon }) => {
        const isHere = isAt(pathname, href);
        const waiting = counts[href] ?? 0;
        return (
          <Link key={href} href={href} aria-current={isHere ? "page" : undefined} className={cx(tabStyle, isHere ? "font-medium text-ink" : "text-muted")}>
            <Icon aria-hidden className="size-5" />
            <span>{label}</span>
            {/* Beside the icon: six names just fit on a small phone, with nothing after them. */}
            {waiting > 0 && (
              <span className="figures absolute top-1.5 left-1/2 ml-3">
                <span className="sr-only">, </span>
                {waiting}
                <span className="sr-only"> waiting</span>
              </span>
            )}
          </Link>
        );
      })}
    </nav>
  );
}

/** On a phone the bar below belongs to the screens, so the account sits on top. */
function TopBar({ onSearch }: { readonly onSearch: () => void }) {
  const { actor, sample } = useSession();
  return (
    <div className="flex items-center justify-between px-7 pt-4 md:hidden sm:px-11 print:hidden">
      <p className="flex items-center gap-2 font-semibold tracking-tight">
        <Mark />
        Northstar
      </p>
      <span className="flex items-center gap-1">
        <IconButton label="Search" onClick={onSearch}>
          <Search className="size-4" />
        </IconButton>
        <Popover
          label={sample ? "Sample data settings" : "Your account"}
          side="bottom"
          align="end"
          trigger={
            <button type="button" className="-mr-2.5 flex h-9 items-center gap-1.5 rounded-lg px-2.5 text-muted transition active:bg-selected">
              {sample ? "Sample data" : actor.name}
              <ChevronsUpDown aria-hidden className="size-4" />
            </button>
          }
        >
          {(close) => <AccountMenu onDone={close} />}
        </Popover>
      </span>
    </div>
  );
}
