"use client";

import { useState } from "react";
import { Modal } from "@/ui/sheet";
import { useCommandKey } from "@/ui/use-command-key";
import { useActionRegistry } from "./actions";

interface ShortcutSheetProps {
  readonly open: boolean;
  readonly onClose: () => void;
  readonly returnFocus: () => void;
}

export function ShortcutSheet({ open, onClose, returnFocus }: ShortcutSheetProps) {
  return (
    <Modal open={open} title="Keyboard shortcuts" onClose={onClose} onClosed={returnFocus}>
      <Shortcuts />
    </Modal>
  );
}

function Shortcuts() {
  const registry = useActionRegistry();
  const commandKey = useCommandKey();
  const [actions] = useState(() => registry.current().filter((action) => action.shortcut));
  const rows = [...actions.map((action) => [action.label, action.shortcut ?? ""] as const), ["Open the chosen row", "Enter"], ["Search and commands", `${commandKey}K`]] as const;
  return (
    <dl className="grid max-h-[55vh] gap-x-10 overflow-y-auto p-5 pt-3 sm:grid-cols-2">
      {rows.map(([label, keys]) => (
        <div key={label} className="flex h-10 items-center justify-between border-b">
          <dt>{label}</dt>
          <dd className="rounded border border-line-strong px-1.5 text-xs leading-5 text-muted">{keys}</dd>
        </div>
      ))}
    </dl>
  );
}
