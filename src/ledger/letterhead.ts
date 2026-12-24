import { type Books, findById } from "./books";
import { cleanLines } from "./names";
import { type Result, fail, ok } from "./result";

/** What a company's invoices look like, and how to pay them. */
export interface Letterhead {
  readonly color: Color;
  readonly address?: string;
  readonly instructions?: string;
  /** Where the picture is. Without a server, the picture itself. */
  readonly logo?: string;
}

/** White text can be read on each, and each can be read on white paper. */
export const COLORS = {
  "#18181b": "Black", "#1d4ed8": "Blue", "#4338ca": "Indigo", "#6d28d9": "Violet", "#be185d": "Pink", "#b91c1c": "Red", "#92400e": "Brown", "#15803d": "Green", "#0f766e": "Teal",
} as const;

export type Color = keyof typeof COLORS;

const isColor = (text: string): text is Color => Object.hasOwn(COLORS, text);

export const ADDRESS = { lines: 6, longest: 300 } as const;
export const INSTRUCTIONS = { lines: 8, longest: 600 } as const;
/** Bytes. Pictures are made small enough before they are sent. */
export const LARGEST_LOGO = 150_000;

/** Only what is named changes. An empty text takes away what was there. */
export interface LetterheadChanges {
  readonly color?: string;
  readonly address?: string;
  readonly instructions?: string;
}

/** An address of a few lines. Empty when there is none. */
export function readAddress(text: string | undefined): Result<{ readonly address?: string }> {
  const address = cleanLines(text ?? "", ADDRESS.lines, ADDRESS.longest);
  if (address === null) return fail("invalid_input", `An address has up to ${ADDRESS.lines} lines and ${ADDRESS.longest} characters.`);
  return ok(address ? { address } : {});
}

function readInstructions(text: string): Result<{ readonly instructions?: string }> {
  const instructions = cleanLines(text, INSTRUCTIONS.lines, INSTRUCTIONS.longest);
  if (instructions === null) return fail("invalid_input", `Payment instructions have up to ${INSTRUCTIONS.lines} lines and ${INSTRUCTIONS.longest} characters.`);
  return ok(instructions ? { instructions } : {});
}

/** They say where money goes, so only an owner may change them. */
const mayChange = (books: Books, actorId: string): boolean => findById(books.people, actorId)?.access === "OWNER";

export function changeLetterhead(books: Books, changes: LetterheadChanges, actorId: string): Result<Letterhead> {
  if (!mayChange(books, actorId)) return fail("not_allowed", "Only an owner can change this.");
  const { color, address, instructions, logo } = books.letterhead;
  if (changes.color !== undefined && !isColor(changes.color)) return fail("invalid_input", "Choose one of the colors.");
  const newAddress = changes.address === undefined ? ok(address ? { address } : {}) : readAddress(changes.address);
  if (!newAddress.ok) return newAddress;
  const newInstructions = changes.instructions === undefined ? ok(instructions ? { instructions } : {}) : readInstructions(changes.instructions);
  if (!newInstructions.ok) return newInstructions;
  return ok({ color: changes.color ?? color, ...newAddress.value, ...newInstructions.value, ...(logo ? { logo } : {}) });
}

/** `picture` is a JPEG in Base64, or empty for none. */
export function changeLogo(books: Books, picture: string, actorId: string): Result<Letterhead> {
  if (!mayChange(books, actorId)) return fail("not_allowed", "Only an owner can change this.");
  const { logo: _, ...rest } = books.letterhead;
  if (picture === "") return ok(rest);
  if (!picture.startsWith("/9j/")) return fail("invalid_input", "This is not a picture that can be used.");
  if (picture.length > Math.ceil(LARGEST_LOGO / 3) * 4) return fail("invalid_input", "This picture is too large.");
  return ok({ ...rest, logo: `data:image/jpeg;base64,${picture}` });
}
