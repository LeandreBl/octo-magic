# octo-magic admin panel

Vite + React + TypeScript, served by the server on `/admin` (built in
`backend/Dockerfile`). Google login; only the verified emails of
`ADMIN_EMAILS` (`.env`) get in. Its API: `backend/src/admin/`.

```sh
npm install && npm run dev   # http://localhost:3001/admin/, API from the server on :8080
```
