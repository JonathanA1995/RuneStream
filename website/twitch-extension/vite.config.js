import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import fs from "fs";
import path from "path";

const certDir = path.resolve(import.meta.dirname, "..", "..", "certs");
const certPath = path.join(certDir, "localhost.pem");
const keyPath = path.join(certDir, "localhost-key.pem");
const hasCert = fs.existsSync(certPath) && fs.existsSync(keyPath);
const https = hasCert ? { cert: fs.readFileSync(certPath), key: fs.readFileSync(keyPath) } : undefined;

// base: "./" - asset/script URLs stay relative, since Twitch serves this from an
// arbitrary Asset Hosting path, not necessarily domain root.
export default defineConfig({
    plugins: [react()],
    base: "./",
    server: { https, port: 9443, strictPort: true },
    preview: { https, port: 9443, strictPort: true },
    build: {
        rollupOptions: {
            input: {
                overlay: path.resolve(import.meta.dirname, "video_overlay.html"),
                config: path.resolve(import.meta.dirname, "config.html"),
            },
        },
    },
});
