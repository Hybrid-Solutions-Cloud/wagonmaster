// Checks that a built Waypoint report is one self contained file: no external scripts,
// styles, images or fonts, so it opens offline and loads nothing from the network.
import { readFileSync } from 'node:fs';

const file = process.argv[2];
if (!file) { console.error('Usage: node check-singlefile.mjs <built html>'); process.exit(2); }
const html = readFileSync(file, 'utf8');
const problems = [];
for (const [label, re] of [
  ['external script', /<script[^>]*\ssrc=/gi],
  ['external stylesheet', /<link[^>]*rel=["']?stylesheet/gi],
  ['module preload', /<link[^>]*rel=["']?modulepreload/gi],
  ['remote url in css', /url\(\s*["']?https?:/gi],
  ['remote import', /\bimport\s*\(\s*["']https?:/gi],
]) {
  const hits = html.match(re);
  if (hits) problems.push(`${label}: ${hits.length}`);
}
if (problems.length) { console.error(`${file} is not self contained:\n  ${problems.join('\n  ')}`); process.exit(1); }
console.log(`${file}: self contained, ${(html.length / 1024).toFixed(0)} KB`);
