"use client";

import { CircleAlert, X } from "lucide-react";
import { AnimatePresence, motion, useIsPresent } from "motion/react";
import { type ReactNode, createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from "react";
import { IconButton } from "./button";
import { Kbd } from "./kbd";
import { SPRING } from "./motion";

export interface ToastAction {
  readonly label: string;
  readonly shortcut?: string;
  readonly run: () => void;
}

interface ToastMessage {
  readonly text: string;
  readonly tone?: "plain" | "problem";
  readonly action?: ToastAction;
}

interface Toast extends ToastMessage {
  readonly id: number;
}

interface Toasts {
  readonly latest: Toast | null;
  readonly show: (message: ToastMessage) => void;
  readonly dismiss: () => void;
}

const LIFETIME_MS = 8000;
const ToastContext = createContext<Toasts | null>(null);

export function useToasts(): Toasts {
  const toasts = useContext(ToastContext);
  if (!toasts) throw new Error("useToasts needs a ToastProvider");
  return toasts;
}

/** One message at a time: a newer one replaces the last, so nothing piles up over the work. */
export function ToastProvider({ children }: { readonly children: ReactNode }) {
  const [latest, setLatest] = useState<Toast | null>(null);
  const nextId = useRef(1);
  const show = useCallback((message: ToastMessage) => setLatest({ ...message, id: nextId.current++ }), []);
  const dismiss = useCallback(() => setLatest(null), []);
  const value = useMemo(() => ({ latest, show, dismiss }), [latest, show, dismiss]);

  return (
    <ToastContext.Provider value={value}>
      {children}
      <div
        data-toasts
        aria-live="polite"
        className="pointer-events-none fixed inset-x-4 bottom-20 z-60 flex justify-center md:right-auto md:bottom-6 md:left-62 md:justify-start"
      >
        <AnimatePresence mode="popLayout">{latest && <ToastCard key={latest.id} toast={latest} onDismiss={dismiss} />}</AnimatePresence>
      </div>
    </ToastContext.Provider>
  );
}

function ToastCard({ toast, onDismiss }: { readonly toast: Toast; readonly onDismiss: () => void }) {
  const [held, setHeld] = useState(false);
  const present = useIsPresent();
  const { action, tone, text } = toast;
  // A problem you can act on waits for you.
  const stays = held || (tone === "problem" && action !== undefined);

  useEffect(() => {
    if (stays) return;
    const timer = setTimeout(onDismiss, LIFETIME_MS);
    return () => clearTimeout(timer);
  }, [stays, onDismiss]);

  return (
    <motion.div
      layout
      // On its way out it is only something to see: the next message is the one to act on.
      inert={!present}
      initial={{ opacity: 0, y: 16, scale: 0.98 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      exit={{ opacity: 0, scale: 0.98, transition: { duration: 0.14 } }}
      transition={SPRING}
      onPointerEnter={() => setHeld(true)}
      onPointerLeave={() => setHeld(false)}
      onFocus={() => setHeld(true)}
      onBlur={() => setHeld(false)}
      className="pointer-events-auto flex max-w-lg items-center gap-1 rounded-xl border border-line-strong bg-raised py-1 pr-1 pl-4"
    >
      {tone === "problem" && <CircleAlert aria-hidden className="mr-1.5 size-4 shrink-0 text-stop" />}
      <p className="py-1.5 pr-3">{text}</p>
      {action && (
        <button
          type="button"
          onClick={() => {
            onDismiss();
            action.run();
          }}
          className="inline-flex h-9 shrink-0 items-center gap-2 rounded-lg px-3 font-medium transition hover:bg-selected active:scale-[0.97]"
        >
          {action.label}
          {action.shortcut && <Kbd>{action.shortcut}</Kbd>}
        </button>
      )}
      <IconButton label="Dismiss" onClick={onDismiss}>
        <X className="size-4" />
      </IconButton>
    </motion.div>
  );
}
