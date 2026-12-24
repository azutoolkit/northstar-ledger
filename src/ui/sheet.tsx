"use client";

import { X } from "lucide-react";
import { AnimatePresence, motion } from "motion/react";
import { Dialog } from "radix-ui";
import type { ReactNode } from "react";
import { IconButton } from "./button";
import { cx } from "./cx";
import { LEAVE, SPRING } from "./motion";
import { useMedia } from "./use-media";

/** A toast sits above an open sheet; pressing its button must not dismiss what is underneath. */
const isToast = (target: EventTarget | null): boolean => target instanceof Element && target.closest("[data-toasts]") !== null;

interface OverlayProps {
  readonly open: boolean;
  readonly onClose: () => void;
  readonly onClosed?: (() => void) | undefined;
  readonly children: ReactNode;
}

interface FrameProps extends OverlayProps {
  readonly className: string;
  readonly from: { readonly x?: string; readonly y?: string | number; readonly scale?: number; readonly opacity?: number };
}

function Frame({ open, onClose, onClosed, className, from, children }: FrameProps) {
  const rest = { x: 0, y: 0, scale: 1, opacity: 1 };
  return (
    <Dialog.Root open={open} onOpenChange={(next) => !next && onClose()}>
      <AnimatePresence>
        {open && (
          <Dialog.Portal forceMount>
            <Dialog.Overlay asChild forceMount>
              <motion.div
                className="fixed inset-0 z-40 bg-veil"
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                exit={{ opacity: 0 }}
                transition={{ duration: 0.18 }}
              />
            </Dialog.Overlay>
            <Dialog.Content
              asChild
              forceMount
              aria-describedby={undefined}
              onOpenAutoFocus={(event) => {
                // Focus the sheet itself, not its close button: it is announced by its title and shows no stray ring.
                if (!(event.currentTarget instanceof HTMLElement) || event.currentTarget.querySelector("[autofocus], [data-autofocus]")) return;
                event.preventDefault();
                event.currentTarget.focus();
              }}
              onInteractOutside={(event) => isToast(event.target) && event.preventDefault()}
              onCloseAutoFocus={(event) => {
                if (!onClosed) return;
                event.preventDefault();
                onClosed();
              }}
            >
              <motion.div className={className} initial={from} animate={rest} exit={{ ...from, transition: LEAVE }} transition={SPRING}>
                {children}
              </motion.div>
            </Dialog.Content>
          </Dialog.Portal>
        )}
      </AnimatePresence>
    </Dialog.Root>
  );
}

/** Slides in from the side, or up from the bottom where a thumb can reach it. Its content is a `DrawerLayout`. */
export function Drawer({ children, ...overlay }: OverlayProps) {
  const isWide = useMedia("(min-width: 40rem)");
  return (
    <Frame
      {...overlay}
      from={isWide ? { x: "100%", y: 0 } : { x: "0%", y: "100%" }}
      className="fixed inset-x-0 bottom-0 z-50 flex max-h-[92dvh] flex-col rounded-t-2xl border-t bg-surface outline-none sm:inset-y-0 sm:left-auto sm:max-h-none sm:w-[30rem] sm:rounded-none sm:border-t-0 sm:border-l"
    >
      {children}
    </Frame>
  );
}

interface DrawerLayoutProps {
  readonly title: string;
  readonly subtitle?: ReactNode;
  readonly footer?: ReactNode;
  readonly children: ReactNode;
}

export function DrawerLayout({ title, subtitle, footer, children }: DrawerLayoutProps) {
  return (
    <>
      <header className="flex items-start gap-3 px-6 pt-5 pb-4">
        <div className="min-w-0 flex-1">
          <Dialog.Title className="truncate text-base font-semibold tracking-tight">{title}</Dialog.Title>
          {subtitle && <div className="mt-0.5 text-muted">{subtitle}</div>}
        </div>
        <Dialog.Close asChild>
          <IconButton label="Close" className="-mt-1.5 -mr-2">
            <X className="size-4" />
          </IconButton>
        </Dialog.Close>
      </header>
      {/* In the tab order, so the arrow keys can scroll what holds nothing else to stop at. */}
      <div role="group" aria-label={title} tabIndex={0} className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-6 pb-8 focus-visible:-outline-offset-2">
        {children}
      </div>
      {footer && <footer className="border-t px-6 pt-4 pb-[max(1rem,env(safe-area-inset-bottom))]">{footer}</footer>}
    </>
  );
}

interface ModalProps extends OverlayProps {
  readonly title: string;
  /** The title is announced but not shown, for a dialog whose first control says enough. */
  readonly titleHidden?: boolean;
}

export function Modal({ title, titleHidden = false, children, ...overlay }: ModalProps) {
  return (
    <Frame
      {...overlay}
      from={{ y: -8, scale: 0.98, opacity: 0 }}
      className="fixed inset-x-4 top-[14vh] z-50 mx-auto max-h-[70vh] max-w-xl overflow-hidden rounded-xl border border-line-strong bg-raised outline-none"
    >
      <Dialog.Title className={cx(titleHidden ? "sr-only" : "px-5 pt-5 text-base font-semibold tracking-tight")}>{title}</Dialog.Title>
      {children}
    </Frame>
  );
}
