import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import fs from "fs";
import path from "path";

const certDir = path.resolve(import.meta.dirname, "..", "certs");
const certPath = path.join(certDir, "localhost.pem");
const keyPath = path.join(certDir, "localhost-key.pem");
const hasCert = fs.existsSync(certPath) && fs.existsSync(keyPath);
const https = hasCert ? { cert: fs.readFileSync(certPath), key: fs.readFileSync(keyPath) } : undefined;

export default defineConfig({
    plugins: [react(), tailwindcss()],
    server: { https, port: 5173, strictPort: true },
    preview: { https, port: 5173, strictPort: true },
});
