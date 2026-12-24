"use client";

import { motion } from "motion/react";
import type { ReactNode } from "react";
import { SETTLE } from "@/ui/motion";

/** A list row that closes the gap behind it when it leaves. Use inside AnimatePresence. */
export function CollapsingRow({ children }: { readonly children: ReactNode }) {
  return (
    <motion.li
      className="overflow-hidden border-b last:border-b-0"
      initial={{ height: 0, opacity: 0 }}
      animate={{ height: "auto", opacity: 1 }}
      exit={{ height: 0, opacity: 0 }}
      transition={SETTLE}
    >
      {children}
    </motion.li>
  );
}
