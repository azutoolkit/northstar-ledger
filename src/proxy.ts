import { createHash } from "node:crypto";
import { type NextRequest, NextResponse } from "next/server";
import { themeScript } from "@/ui/theme-script";

const THEME_SCRIPT = `'sha256-${createHash("sha256").update(themeScript).digest("base64")}'`;

/** React explains errors with `eval`, only while developing. */
const EVAL = process.env.NODE_ENV === "development" ? " 'unsafe-eval'" : "";

/**
 * What a page may load and who may show it. Scripts need this answer's own nonce, which Next.js puts on its scripts because
 * it finds this header on the request. Styles may be inline, because sheets and menus lock the page's scrolling with one.
 */
const policy = (nonce: string): string =>
  [
    "default-src 'self'",
    `script-src 'self' 'nonce-${nonce}' ${THEME_SCRIPT} 'strict-dynamic'${EVAL}`,
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob:",
    "object-src 'none'",
    "base-uri 'none'",
    "form-action 'self'",
    "frame-ancestors 'none'",
  ].join("; ");

export function proxy(request: NextRequest): NextResponse {
  const csp = policy(crypto.randomUUID());
  const headers = new Headers(request.headers);
  headers.set("Content-Security-Policy", csp);
  const response = NextResponse.next({ request: { headers } });
  response.headers.set("Content-Security-Policy", csp);
  return response;
}

export const config = { matcher: "/((?!_next/static|v1/).*)" };
