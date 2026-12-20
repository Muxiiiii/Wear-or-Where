#!/usr/bin/env node
/**
 * Check production dependency licenses against AGENTS.md §7 / ADR-0007.
 * LGPL and other "needs confirmation" licenses fail until Muxi confirms them.
 */
import { init } from "license-checker-rseidelsohn";
import { promisify } from "node:util";

const check = promisify(init);

const ALLOWED = new Set([
  "MIT",
  "Apache-2.0",
  "BSD-2-Clause",
  "BSD-3-Clause",
  "ISC",
  "0BSD",
  "CC0-1.0",
  "Unlicense",
  "UNLICENSED",
  "OFL-1.1",
  "SIL OFL 1.1",
  "CC-BY-4.0",
]);

const FORBIDDEN = ["GPL", "AGPL", "SSPL", "BUSL", "CC-BY-NC"];

function licensesOf(value) {
  if (Array.isArray(value)) return value.flatMap(licensesOf);
  return String(value ?? "UNKNOWN")
    .replace(/\*$/, "")
    .split(/\s+(?:OR|AND)\s+/i)
    .map((part) => part.replace(/[()]/g, "").trim())
    .filter(Boolean);
}

const packages = await check({
  start: process.cwd(),
  production: true,
});

const problems = [];

for (const [name, info] of Object.entries(packages)) {
  if (name.startsWith("wear-or-where@")) continue;
  const licenses = licensesOf(info.licenses);
  for (const license of licenses) {
    const upper = license.toUpperCase();
    if (upper.includes("LGPL") || upper.includes("MPL")) {
      problems.push(
        `${name}: license ${license} needs Product Owner confirmation`,
      );
    } else if (FORBIDDEN.some((item) => upper.includes(item))) {
      problems.push(`${name}: forbidden license ${license}`);
    } else if (!ALLOWED.has(license)) {
      problems.push(`${name}: license ${license} is not on the allowlist`);
    }
  }
}

if (problems.length > 0) {
  console.error("License check failed:");
  for (const problem of problems) console.error(`- ${problem}`);
  process.exit(1);
}

console.log(
  `License check passed for ${Object.keys(packages).length} production packages.`,
);
