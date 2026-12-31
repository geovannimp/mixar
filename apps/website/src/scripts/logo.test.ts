// @vitest-environment node
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { experimental_AstroContainer as AstroContainer } from "astro/container";
import { describe, expect, it } from "vitest";

import Logo from "../components/Logo.astro";

const source = readFileSync(
  fileURLToPath(new URL("../../../../docs/design/logo/mixar-logo-dark.svg", import.meta.url)),
  "utf8",
);
const shapes = (svg: string) => [...svg.matchAll(/ d="([^"]+)"/g)].map((m) => m[1]);

describe("Logo", () => {
  it("draws the two logo shapes from the source SVG and themes them", async () => {
    const container = await AstroContainer.create();
    const html = await container.renderToString(Logo);

    expect(shapes(html)).toEqual(shapes(source));
    expect(shapes(html)).toHaveLength(2);
    expect(html).toContain('viewBox="0 -67.15 945.99 212.65"');
    expect(html).toContain('role="img"');
    expect(html).toContain("<title>Mixar</title>");
    expect(html).toContain("fill-[#09090B] dark:fill-white");
    expect(html).toContain("fill-[#0F766E] dark:fill-[#2DD4BF]");
  });

  it("puts a caller class on the svg", async () => {
    const container = await AstroContainer.create();
    const html = await container.renderToString(Logo, {
      props: { class: "h-auto w-[95px]" },
    });

    expect(html).toContain('<svg');
    expect(html).toMatch(/<svg[^>]*class="[^"]*h-auto w-\[95px\][^"]*"/);
  });
});
