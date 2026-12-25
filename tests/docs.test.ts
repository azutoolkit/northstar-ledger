import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, normalize } from "node:path";
import { describe, expect, it } from "vitest";

const REPOSITORY = "https://github.com/azutoolkit/northstar-ledger/blob/main/";
const inDocs = readdirSync("docs", { recursive: true, encoding: "utf8" }).filter((path) => path.endsWith(".md")).map((path) => join("docs", path));
const pages = ["README.md", "server/README.md", ...inDocs];

const withoutCode = (text: string) => text.replace(/^```[\s\S]*?^```/gm, "");
const anchorOf = (heading: string) => heading.toLowerCase().replace(/[^\p{L}\p{N}\s_-]/gu, "").trim().replace(/\s/g, "-");
const anchorsIn = (path: string) => [...withoutCode(readFileSync(path, "utf8")).matchAll(/^#+ (.+)$/gm)].map(([, heading = ""]) => anchorOf(heading));

/** Where the links and pictures of a page lead, as far as that is in this repository. */
function targetsOf(page: string): string[] {
  const text = withoutCode(readFileSync(page, "utf8"));
  const found = [...text.matchAll(/\]\(([^)\s]+)\)/g), ...text.matchAll(/(?:src|srcset|href)="([^"]+)"/g)].map(([, target = ""]) => target);
  return found.flatMap((target) => {
    if (target.startsWith(REPOSITORY)) return [target.slice(REPOSITORY.length)];
    if (/^[a-z]+:/.test(target)) return [];
    return [target.startsWith("#") ? page + target : normalize(join(dirname(page), target))];
  });
}

describe("documentation", () => {
  it.each(pages)("%s links only to what exists", (page) => {
    const broken = targetsOf(page).filter((target) => {
      const [path = "", anchor] = target.split("#");
      return !existsSync(path) || (anchor !== undefined && !anchorsIn(path).includes(anchor));
    });
    expect(broken).toEqual([]);
  });

  it.each(["docs/SUMMARY.md", "docs/README.md"])("%s lists every page", (list) => {
    const lists = ["docs/SUMMARY.md", "docs/README.md"];
    expect(inDocs.filter((page) => !lists.includes(page) && !targetsOf(list).includes(page))).toEqual([]);
  });
});
