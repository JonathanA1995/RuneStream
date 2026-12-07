import { copyFileSync, mkdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));
const outDir = path.resolve(here, "..", "dist-demo", "dev");

mkdirSync(outDir, { recursive: true });
for (const name of ["sample-data.js", "mock-twitch.js", "demo-tour.js"]) {
    copyFileSync(path.join(here, name), path.join(outDir, name));
}
