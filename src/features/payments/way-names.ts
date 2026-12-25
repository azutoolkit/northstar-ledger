import type { Way } from "@/ledger/payment-runs";

export const WAY_NAMES = { FILE: "Bank file", PLAID: "Plaid" } as const satisfies Record<Way, string>;
