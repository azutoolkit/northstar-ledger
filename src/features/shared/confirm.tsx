import { Button } from "@/ui/button";

interface ConfirmProps {
  readonly text: string;
  /** Why it cannot be done, if it cannot. */
  readonly problem?: string | undefined;
  readonly label: string;
  readonly onCancel: () => void;
  readonly onConfirm: () => void;
}

/** Asks once more, in the footer of a drawer, before something that cannot be undone. */
export function Confirm({ text, problem, label, onCancel, onConfirm }: ConfirmProps) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="min-w-40 flex-1 text-pretty text-muted">{problem ?? text}</p>
      <div className="flex gap-2">
        <Button variant="ghost" autoFocus={problem !== undefined} onClick={onCancel}>Keep it</Button>
        <Button variant="danger" autoFocus={problem === undefined} disabled={problem !== undefined} onClick={onConfirm}>{label}</Button>
      </div>
    </div>
  );
}
