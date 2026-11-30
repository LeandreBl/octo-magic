import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// Served by the server on /admin. In development the API (and the site's
// fonts) come from the server on :8080 (docker compose up, or npm run start:dev).
export default defineConfig({
  base: "/admin/",
  plugins: [react()],
  build: { target: "es2022" },
  server: {
    port: 3001,
    proxy: { "/api": "http://localhost:8080", "/assets": "http://localhost:8080" },
  },
});
