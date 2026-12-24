export type LedgerErrorCode =
  | "not_found"
  | "already_decided"
  | "already_posted"
  | "stale"
  | "unbalanced"
  | "invalid_line"
  | "invalid_input"
  | "period_closed"
  | "duplicate_bill"
  | "bank_unverified"
  | "same_approver"
  | "not_reversible"
  | "overpaid"
  | "wrong_state"
  | "not_allowed"
  | "books_disagree";

export interface LedgerError {
  readonly code: LedgerErrorCode;
  readonly message: string;
}

export type Result<T> =
  | { readonly ok: true; readonly value: T }
  | { readonly ok: false; readonly error: LedgerError };

export const ok = <T>(value: T): Result<T> => ({ ok: true, value });

export const fail = (code: LedgerErrorCode, message: string): Result<never> => ({
  ok: false,
  error: { code, message },
});
