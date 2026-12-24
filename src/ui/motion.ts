import type { Transition } from "motion/react";

/** Sheets and dialogs: quick to arrive, with just enough give to feel held. */
export const SPRING: Transition = { type: "spring", stiffness: 420, damping: 40, mass: 0.9 };

/** Rows closing up and panels unfolding. */
export const SETTLE: Transition = { duration: 0.26, ease: [0.22, 1, 0.36, 1] };

/** Leaving takes less attention than arriving. */
export const LEAVE: Transition = { duration: 0.16, ease: [0.4, 0, 1, 1] };
