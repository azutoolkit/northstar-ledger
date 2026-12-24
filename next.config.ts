import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants";

const HEADERS = [
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Referrer-Policy", value: "same-origin" },
  { key: "Cross-Origin-Opener-Policy", value: "same-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
];

export default function config(phase: string): NextConfig {
  /**
   * Only `next dev` passes requests on to the Azu server. In production `deploy/Caddyfile` does: Next.js hands on whatever
   * address a visitor claims to have, and the server counts attempts by address.
   */
  const server = phase === PHASE_DEVELOPMENT_SERVER ? process.env.NORTHSTAR_API_URL : undefined;
  return {
    reactStrictMode: true,
    poweredByHeader: false,
    devIndicators: false,
    headers: () => Promise.resolve([{ source: "/:path*", headers: HEADERS }]),
    ...(server
      ? {
          env: { NEXT_PUBLIC_BOOKS: "server" },
          rewrites: () => Promise.resolve([{ source: "/v1/:path*", destination: `${server}/v1/:path*` }]),
        }
      : {}),
  };
}
