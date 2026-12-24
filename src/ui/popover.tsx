"use client";

import { AnimatePresence, motion } from "motion/react";
import { Popover as Radix } from "radix-ui";
import { type ReactNode, useState } from "react";

interface PopoverProps {
  readonly trigger: ReactNode;
  readonly label: string;
  readonly side?: "top" | "bottom";
  readonly align?: "start" | "end";
  readonly children: (close: () => void) => ReactNode;
}

export function Popover({ trigger, label, side = "bottom", align = "start", children }: PopoverProps) {
  const [open, setOpen] = useState(false);
  return (
    <Radix.Root open={open} onOpenChange={setOpen}>
      <Radix.Trigger asChild>{trigger}</Radix.Trigger>
      <AnimatePresence>
        {open && (
          <Radix.Portal forceMount>
            <Radix.Content asChild forceMount aria-label={label} side={side} align={align} sideOffset={6} collisionPadding={12}>
              <motion.div
                className="z-50 max-h-[min(26rem,var(--radix-popover-content-available-height))] w-64 origin-(--radix-popover-content-transform-origin) overflow-y-auto rounded-xl border border-line-strong bg-raised p-1.5"
                initial={{ opacity: 0, scale: 0.97 }}
                animate={{ opacity: 1, scale: 1 }}
                exit={{ opacity: 0, scale: 0.97 }}
                transition={{ duration: 0.14 }}
              >
                {children(() => setOpen(false))}
              </motion.div>
            </Radix.Content>
          </Radix.Portal>
        )}
      </AnimatePresence>
    </Radix.Root>
  );
}
