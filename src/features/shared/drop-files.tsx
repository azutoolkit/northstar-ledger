"use client";

import { type ReactNode, useEffect, useState } from "react";

interface DropFilesProps {
  readonly onDrop: (files: readonly File[]) => void;
  /** What will happen, shown while files are held over the page. */
  readonly children: ReactNode;
}

const holdsFiles = (event: DragEvent): boolean => event.dataTransfer?.types.includes("Files") ?? false;

/** Takes files dropped anywhere on the page. Without it, the browser would leave the page to show the file. */
export function DropFiles({ onDrop, children }: DropFilesProps) {
  const [isOver, setIsOver] = useState(false);

  useEffect(() => {
    const over = (event: DragEvent) => {
      if (!holdsFiles(event)) return;
      event.preventDefault();
      setIsOver(true);
    };
    const leave = (event: DragEvent) => {
      // Moving from one element to another leaves the first, and not the page.
      if (event.relatedTarget === null) setIsOver(false);
    };
    const drop = (event: DragEvent) => {
      if (!holdsFiles(event)) return;
      event.preventDefault();
      setIsOver(false);
      const files = Array.from(event.dataTransfer?.files ?? []);
      if (files.length > 0) onDrop(files);
    };
    window.addEventListener("dragover", over);
    window.addEventListener("dragleave", leave);
    window.addEventListener("drop", drop);
    return () => {
      window.removeEventListener("dragover", over);
      window.removeEventListener("dragleave", leave);
      window.removeEventListener("drop", drop);
    };
  }, [onDrop]);

  if (!isOver) return null;
  return (
    <div className="pointer-events-none fixed inset-3 z-60 grid place-items-center rounded-2xl border-2 border-dashed border-accent bg-veil p-6">
      <p className="rounded-xl border bg-raised px-5 py-4 text-center font-medium text-balance">{children}</p>
    </div>
  );
}
