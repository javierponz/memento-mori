import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const root = fileURLToPath(new URL("..", import.meta.url));
const allFiles = [];

function walk(directory) {
  for (const entry of readdirSync(directory)) {
    if ([".git", "node_modules", "dist", "__pycache__", ".pytest_cache", ".DS_Store"].includes(entry)) {
      continue;
    }
    const path = join(directory, entry);
    if (statSync(path).isDirectory()) {
      walk(path);
    } else {
      allFiles.push(path);
    }
  }
}

// Binary if a NUL byte appears in the first 8000 bytes: the same heuristic
// git uses. A list of extensions falls short as soon as a new format appears
// (.ico broke this once); checking the content instead of the extension does
// not depend on maintaining that list.
function isBinary(path) {
  const buffer = readFileSync(path);
  return buffer.subarray(0, 8000).includes(0);
}

walk(root);
for (const path of allFiles) {
  if (isBinary(path)) {
    continue;
  }
  const content = readFileSync(path, "utf8");
  const invalid = Array.from(content).find((character) => {
    const code = character.codePointAt(0);
    return code < 32 && ![9, 10, 13].includes(code);
  });
  assert.equal(invalid, undefined, `${path} contains an unexpected control character`);
}

const html = readFileSync(join(root, "app/index.html"), "utf8");
const main = readFileSync(join(root, "app/main.js"), "utf8");
const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));

assert.match(html, /<html lang="en">/);
assert.match(html, /<title>Memento Mori · Your time in perspective<\/title>/);
assert.match(html, new RegExp(`styles\\.css\\?v=${pkg.version.replaceAll(".", "\\.")}`));
assert.match(html, new RegExp(`main\\.js\\?v=${pkg.version.replaceAll(".", "\\.")}`));
assert.equal((html.match(/<h1/g) || []).length, 1, "the page needs one h1");
// The web is no longer "text without art": it now shows the same emblem as the
// menu bar, so it is recognised as the same product. What we guard here is not
// "zero SVG" but "only that canonical glyph" -the same geometry as
// assets/skull.svg and skullImage() in Swift-, not an icon library creeping in
// over time.
const svgCount = (html.match(/<svg\b/gi) || []).length;
// Three preview chips (macOS/Windows/Waybar) + the header mark +
// the large orb emblem + the small footer mark.
assert.equal(svgCount, 6, "expected exactly the six canonical skull glyphs, no other inline SVG");
const skullMarkers = (html.match(/cx="20\.8" cy="38" r="12"/g) || []).length;
assert.equal(skullMarkers, svgCount, "every inline <svg> must be the canonical skull glyph, not other artwork");
assert.doesNotMatch(`${html}\n${main}`, /component workbench|preview harness|teleprompter/i);
// The widget is the main product; the web is its online demo and deliberately
// uses the same model, lifestyle factors included
// (see docs/product-requirements.md). They are no longer banned here.
assert.match(html, /og\.png/);
assert.match(main, /PROFILE_STORAGE_KEY/);
assert.match(main, /INTENTION_STORAGE_KEY/);

console.log("lint checks passed");
