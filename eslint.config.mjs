import nextVitals from "eslint-config-next/core-web-vitals";
import nextTypescript from "eslint-config-next/typescript";

/** Each layer may only look down: features > data > ledger, and ui knows none of them. */
const forbid = (files, patterns, message) => ({
  files,
  ignores: ["**/*.test.ts"],
  rules: { "no-restricted-imports": ["error", { patterns: [{ group: patterns, message }] }] },
});

const config = [
  ...nextVitals,
  ...nextTypescript,
  {
    rules: {
      "@typescript-eslint/no-explicit-any": "error",
      "@typescript-eslint/no-non-null-assertion": "error",
      "@typescript-eslint/no-unused-vars": ["error", { varsIgnorePattern: "^_" }],
    },
  },
  forbid(["src/ledger/**"], ["@/*", "react", "next/*"], "The ledger rules stand alone."),
  forbid(["src/ui/**"], ["@/*"], "Primitives know nothing about the product."),
  forbid(["src/data/**"], ["@/features/*", "@/ui/*"], "Data does not know who shows it."),
  forbid(["src/features/**"], ["@/data/seed", "@/data/mock-client", "@/data/client"], "Reach data through its hooks."),
  { ignores: ["server/**", ".next/**", "next-env.d.ts", "test-results/**", "playwright-report/**"] },
];

export default config;
