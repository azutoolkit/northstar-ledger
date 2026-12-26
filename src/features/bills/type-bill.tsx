"use client";

import { useRef } from "react";
import { useWork } from "@/data/use-work";
import { useLedger } from "@/data/use-ledger";
import { useOpenItem } from "@/features/shared/use-open-item";
import { Button } from "@/ui/button";
import { Drawer } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";
import { NewBill } from "./new-bill";

const NEW = "new";

/** The way to a bill without a document, wherever bills are. Missing where no server would check it. */
export function TypeBill({ vendorId }: { readonly vendorId?: string }) {
  const { books } = useLedger();
  const isOffered = useWork() !== null;
  const { show } = useToasts();
  const { id, open, close } = useOpenItem("typed");
  const button = useRef<HTMLButtonElement>(null);
  if (!isOffered || !books) return null;
  return (
    <>
      <Button ref={button} onClick={() => open(NEW)}>Type in a bill</Button>
      <Drawer open={id === NEW} onClose={close} onClosed={() => button.current?.focus()}>
        <NewBill
          books={books} vendorId={vendorId}
          onDone={(number) => {
            show({ text: `Bill ${number} goes to the queue` });
            close();
          }}
        />
      </Drawer>
    </>
  );
}
