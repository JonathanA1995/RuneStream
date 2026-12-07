import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import path from "path";

export default defineConfig({
    plugins: [react()],
    base: "./",
    build: {
        outDir: path.resolve(import.meta.dirname, "dist-demo"),
        emptyOutDir: true,
        rollupOptions: {
            input: path.resolve(import.meta.dirname, "demo.html"),
        },
    },
});
