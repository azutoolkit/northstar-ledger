"use client";

import { useCallback, useState } from "react";
import type { Result } from "@/ledger/result";
import { useToasts } from "@/ui/toast";

/** What the server can have read. */
export const READABLE = "application/pdf,image/png,image/jpeg";
const MAX_BYTES = 10 * 1024 * 1024;

const inBase64 = (file: File): Promise<string> =>
  new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(new Error("The file could not be read."));
    // A data URL: what follows the comma is the file.
    reader.onload = () => resolve(typeof reader.result === "string" ? reader.result.slice(reader.result.indexOf(",") + 1) : "");
    reader.readAsDataURL(file);
  });

export interface FileToSend {
  readonly name: string;
  /** In Base64. */
  readonly content: string;
}

/** Sends files one by one, and says what went wrong with each. Pass the same function while nothing changes. */
export function useSendingFiles(send: (file: FileToSend) => Promise<Result<unknown>>) {
  const { show } = useToasts();
  const [sending, setSending] = useState<readonly string[]>([]);

  const complain = useCallback((text: string) => show({ text, tone: "problem" }), [show]);

  const addOne = useCallback(
    async (file: File) => {
      if (file.size > MAX_BYTES) return complain(`${file.name} is larger than 10 MB.`);
      setSending((names) => [...names, file.name]);
      try {
        const sent = await send({ name: file.name, content: await inBase64(file) });
        if (!sent.ok) complain(sent.error.message);
      } catch {
        complain(`${file.name} could not be read from this device.`);
      } finally {
        setSending((names) => names.filter((_, index) => index !== names.indexOf(file.name)));
      }
    },
    [send, complain],
  );
  const add = useCallback((files: Iterable<File>) => void Array.from(files, addOne), [addOne]);

  return { sending, add, complain };
}
