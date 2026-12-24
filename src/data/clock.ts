import type { IsoDate } from "@/ledger/calendar";

/** The sample company lives on this day, so its ages and due dates read the same whenever it is opened. */
export const NOW = "2026-12-24T14:20:00Z";
export const TODAY: IsoDate = "2026-12-24";

/** How far this device's clock is behind the server's. Null while time stands still. */
let behind: number | null = null;

/** Goes by the server's clock, whatever this device believes. */
export function followServer(serverNow: string): void {
  behind = Date.parse(serverNow) - Date.now();
}

export function standStill(): void {
  behind = null;
}

export const now = (): string => (behind === null ? NOW : `${new Date(Date.now() + behind).toISOString().slice(0, 19)}Z`);
export const today = (): IsoDate => now().slice(0, 10) as IsoDate;
