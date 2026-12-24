"use client";

import { useCallback, useMemo, useState } from "react";
import { useWork } from "@/data/use-work";
import type { IncomingDocument } from "@/ledger/books";
import { useToasts } from "@/ui/toast";

const MAX_BYTES = 10 * 1024 * 1024;

const inBase64 = (file: File): Promise<string> =>
  new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(new Error("The file could not be read."));
    // A data URL: what follows the comma is the file.
    reader.onload = () => resolve(typeof reader.result === "string" ? reader.result.slice(reader.result.indexOf(",") + 1) : "");
    reader.readAsDataURL(file);
  });

/** Sends bills to be read. Null when nobody could read them. */
export function useIncomingBills() {
  const work = useWork();
  const { show } = useToasts();
  const [sending, setSending] = useState<readonly string[]>([]);

  const complain = useCallback((text: string) => show({ text, tone: "problem" }), [show]);

  const addOne = useCallback(
    async (file: File) => {
      if (!work) return;
      if (file.size > MAX_BYTES) return complain(`${file.name} is larger than 10 MB.`);
      setSending((names) => [...names, file.name]);
      try {
        const content = await inBase64(file);
        const sent = await work.ask((client, by) => client.addBill({ ...by, name: file.name, content }));
        if (!sent.ok) complain(sent.error.message);
      } catch {
        complain(`${file.name} could not be read from this device.`);
      } finally {
        setSending((names) => names.filter((_, index) => index !== names.indexOf(file.name)));
      }
    },
    [work, complain],
  );
  const add = useCallback((files: Iterable<File>) => void Array.from(files, addOne), [addOne]);

  const decide = useCallback(
    async (document: IncomingDocument, what: "retry" | "dismiss") => {
      const done = await work?.ask((client, by) => client.decideOnDocument({ ...by, documentId: document.id, what }));
      if (done && !done.ok) complain(done.error.message);
    },
    [work, complain],
  );

  return useMemo(() => (work ? { sending, add, decide } : null), [work, sending, add, decide]);
}
