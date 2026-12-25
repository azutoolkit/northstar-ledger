"use client";

import { CircleAlert, LoaderCircle } from "lucide-react";
import { AnimatePresence } from "motion/react";
import type { ReactNode } from "react";
import { Button } from "@/ui/button";
import { CollapsingRow } from "./collapsing-row";

interface IncomingFile {
  readonly id: string;
  readonly name: string;
  readonly status: string;
  readonly problem?: string;
}

interface IncomingFilesProps<T extends IncomingFile> {
  readonly sending: readonly string[];
  readonly files: readonly T[];
  /** Missing for somebody who may only look. */
  readonly onDecide?: ((file: T, what: "retry" | "dismiss") => void) | undefined;
  /** The row of a file that was read, where that is not the end of its way. */
  readonly ready?: (file: T) => ReactNode;
}

/** Files on their way into the books. */
export function IncomingFiles<T extends IncomingFile>({ sending, files, onDecide, ready }: IncomingFilesProps<T>) {
  return (
    <section aria-label="Coming in" aria-live="polite" className="mb-9 empty:hidden">
      <ul className="border-y empty:hidden">
        <AnimatePresence initial={false}>
          {sending.map((name, index) => (
            <CollapsingRow key={`${name}-${index}`}>
              <Row icon={<Busy />} name={name} detail="Sending" />
            </CollapsingRow>
          ))}
          {files.map((file) => (
            <CollapsingRow key={file.id}>
              {file.status === "FAILED" ? (
                <Row icon={<CircleAlert aria-hidden className="size-4 text-stop" />} name={file.name} detail={file.problem ?? "This file could not be read."}>
                  {onDecide && (
                    <>
                      <Button variant="ghost" onClick={() => onDecide(file, "dismiss")}>
                        Dismiss
                      </Button>
                      <Button onClick={() => onDecide(file, "retry")}>Try again</Button>
                    </>
                  )}
                </Row>
              ) : file.status === "READY" && ready ? (
                ready(file)
              ) : (
                <Row icon={<Busy />} name={file.name} detail="Being read" />
              )}
            </CollapsingRow>
          ))}
        </AnimatePresence>
      </ul>
    </section>
  );
}

const Busy = () => <LoaderCircle aria-hidden className="size-4 animate-spin text-muted motion-reduce:animate-none" />;

interface RowProps {
  readonly icon: ReactNode;
  readonly name: string;
  readonly detail: string;
  readonly children?: ReactNode;
}

function Row({ icon, name, detail, children }: RowProps) {
  return (
    <div className="flex min-h-16 flex-wrap items-center gap-x-4 gap-y-2 px-3 py-3">
      <span className="shrink-0">{icon}</span>
      <span className="min-w-0 flex-1 basis-40">
        <span className="block truncate font-medium">{name}</span>
        <span className="mt-0.5 block text-pretty text-muted">{detail}</span>
      </span>
      {children && <span className="flex gap-2">{children}</span>}
    </div>
  );
}
