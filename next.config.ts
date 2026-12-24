import type { NextConfig } from "next";

/** Where the Azu server is. The browser reaches it through this app, so there is one origin and no CORS. */
const server = process.env.NORTHSTAR_API_URL;

const config: NextConfig = {
  reactStrictMode: true,
  poweredByHeader: false,
  devIndicators: false,
  ...(server
    ? {
        env: { NEXT_PUBLIC_BOOKS: "server" },
        rewrites: () => Promise.resolve([{ source: "/v1/:path*", destination: `${server}/v1/:path*` }]),
      }
    : {}),
};

export default config;
