"use client";

import { useState } from "react";
import { useWork } from "@/data/use-work";
import { FileButton } from "@/ui/file-button";
import { useToasts } from "@/ui/toast";

const MAX_BYTES = 2 * 1024 * 1024;

const lines = (count: number): string => `${count} ${count === 1 ? "line" : "lines"}`;

function summary(added: number, known: number): string {
  if (added === 0) return known === 1 ? "The one line in it is already here." : `All ${lines(known)} are already here.`;
  return known === 0 ? `${lines(added)} added.` : `${lines(added)} added. ${known} already here.`;
}

/** Takes the CSV a bank offers for download. Not shown when the browser keeps the books. */
export function ImportStatement() {
  const work = useWork();
  const { show } = useToasts();
  const [isBusy, setIsBusy] = useState(false);
  if (!work) return null;

  const send = async (file: File) => {
    if (file.size > MAX_BYTES) return show({ text: "This file is larger than 2 MB. Export fewer months at a time.", tone: "problem" });
    setIsBusy(true);
    try {
      const content = await file.text();
      const sent = await work.ask((client, by) => client.importStatement({ ...by, name: file.name, content }));
      show(sent.ok ? { text: summary(sent.value.added, sent.value.known) } : { text: sent.error.message, tone: "problem" });
    } catch {
      show({ text: `${file.name} could not be read from this device.`, tone: "problem" });
    } finally {
      setIsBusy(false);
    }
  };

  return (
    <FileButton label="Bank statement" accept=".csv,text/csv" disabled={isBusy} onChoose={([file]) => file && void send(file)}>
      Import statement
    </FileButton>
  );
}
