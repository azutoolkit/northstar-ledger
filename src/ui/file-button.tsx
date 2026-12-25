"use client";

import { Plus } from "lucide-react";
import { type ReactNode, useRef } from "react";
import { Button } from "./button";

interface FileButtonProps {
  /** Names the hidden input, for tests and for assistive technology that finds it. */
  readonly label: string;
  /** What the picker offers, as the `accept` of an input. */
  readonly accept: string;
  readonly multiple?: boolean;
  readonly disabled?: boolean;
  /** A plus unless something else is meant. */
  readonly icon?: ReactNode;
  readonly onChoose: (files: readonly File[]) => void;
  readonly children: ReactNode;
}

export function FileButton({ label, accept, multiple = false, disabled = false, icon = <Plus aria-hidden className="size-4" />, onChoose, children }: FileButtonProps) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <input
        ref={input}
        type="file"
        hidden
        aria-label={label}
        accept={accept}
        multiple={multiple}
        onChange={(event) => {
          const files = Array.from(event.target.files ?? []);
          // The same file can be chosen again.
          event.target.value = "";
          if (files.length > 0) onChoose(files);
        }}
      />
      <Button disabled={disabled} onClick={() => input.current?.click()}>
        {icon}
        {children}
      </Button>
    </>
  );
}
