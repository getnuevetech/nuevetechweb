# Deploy with Docker (Amazon Lightsail)

This app is a single Node process: Vite-built React UI + Hono/tRPC API (`npm start` → `dist/boot.js` on port **3000**). MySQL is required for auth, CMS, and contact forms.

## Quick start (any Docker host)

```bash
cp .env.docker.example .env
# fill APP_ID, APP_SECRET, VITE_*, KIMI_*, passwords

docker compose up --build -d
```

App: `http://SERVER_IP:3000`  
Schema sync runs automatically on startup (`RUN_DB_PUSH=1`).

---

## Lightsail instance + Docker Compose (recommended)

Use a normal Lightsail **OS instance** (Ubuntu), install Docker, run Compose. Easiest way to co-locate the app and MySQL.

### 1. Create the instance
- Blueprint: **Ubuntu 24.04** (or 22.04)
- Size: **2 GB RAM** preferred (image build needs memory)
- Networking: open **SSH (22)**, **HTTP (80)**, **HTTPS (443)**
- Attach a **static IP**; point your domain A record at it

### 2. Install Docker
```bash
sudo apt update && sudo apt install -y ca-certificates curl
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER
# log out/in, then:
docker compose version
```

### 3. Clone and configure
```bash
sudo mkdir -p /var/www/nuevetech && sudo chown $USER:$USER /var/www/nuevetech
cd /var/www/nuevetech
git clone https://github.com/getnuevetech/nuevetechweb.git .
cp .env.docker.example .env
nano .env
```

Required values for the **public marketing site**:
| Variable | Notes |
|----------|--------|
| `MYSQL_*` / `DATABASE_URL` | Must match; host must be `db` when using Compose MySQL |

Optional (only if you want `/login` + `/admin` CMS via Kimi OAuth):
| Variable | Notes |
|----------|--------|
| `APP_ID` / `APP_SECRET` | Kimi OAuth app credentials |
| `VITE_APP_ID` / `VITE_KIMI_AUTH_URL` | Baked into the frontend at **image build** time |
| `KIMI_AUTH_URL` / `KIMI_OPEN_URL` | Backend OAuth endpoints |
| `OWNER_UNION_ID` | That user becomes admin on first login |

If using admin login, register this OAuth redirect URI with Kimi:

`https://YOUR_DOMAIN/api/oauth/callback`

### 4. Build and run
```bash
docker compose up --build -d
docker compose ps
docker compose logs -f app
```

### 5. Put Nginx + TLS in front (host)
Map the app only on localhost by setting in `.env`:

```bash
APP_HOST_PORT=127.0.0.1:3000
MYSQL_HOST_PORT=127.0.0.1:3306
```

Then:

```bash
sudo apt install -y nginx certbot python3-certbot-nginx
```

`/etc/nginx/sites-available/nuevetech`:

```nginx
server {
  listen 80;
  server_name YOUR_DOMAIN;

  client_max_body_size 50M;

  location / {
    proxy_pass http://127.0.0.1:3000;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
  }
}
```

```bash
sudo ln -sf /etc/nginx/sites-available/nuevetech /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d YOUR_DOMAIN
```

### 6. Updates
```bash
cd /var/www/nuevetech
git pull
docker compose up --build -d
```

Rebuild is required after changing any `VITE_*` value.

---

## Lightsail Container Service (optional)

Compose MySQL does **not** run on Container Service. Use a **Lightsail MySQL database** (or other managed MySQL) and deploy only the app image.

```bash
# on a build machine with Docker
docker build \
  --build-arg VITE_KIMI_AUTH_URL=https://auth.kimi.com \
  --build-arg VITE_APP_ID=YOUR_APP_ID \
  -t nuevetech-web:latest .

# push to a registry Lightsail can pull (ECR, Docker Hub, GHCR), then
# create a Lightsail container deployment with env:
# NODE_ENV=production
# PORT=3000
# APP_ID, APP_SECRET, DATABASE_URL, KIMI_AUTH_URL, KIMI_OPEN_URL, OWNER_UNION_ID
# RUN_DB_PUSH=1 (first deploy), then set 0
```

Open container power/ports for HTTPS via Lightsail’s public endpoint, and set `DATABASE_URL` to the managed DB endpoint (allow the container service on the DB firewall).

---

## Useful commands

```bash
docker compose logs -f app
docker compose logs -f db
docker compose exec app sh
docker compose down          # stop (keeps MySQL volume)
docker compose down -v       # stop and DELETE database volume
```

Health: container healthcheck hits `/`. API smoke test: `/api/trpc/ping`.

### If app loops on “Waiting for database…”

`db` can be healthy while the app still cannot log in.

```bash
# See the real error (after pulling the entrypoint fix)
docker compose logs --tail=50 app

# Inspect what the app is using (password redacted in new logs)
docker compose exec app printenv DATABASE_URL

# Must use host "db", and password must match MYSQL_PASSWORD
grep -E '^(MYSQL_|DATABASE_URL=)' .env
```

If you changed MySQL passwords after the first successful `db` start, the volume still has the **old** password. Reset it (destroys DB data):

```bash
# Make sure .env MYSQL_* and DATABASE_URL all match first
docker compose down -v
docker compose up -d --build
docker compose logs -f app
```

### If `db` is unhealthy

```bash
docker compose logs db
docker compose ps
free -h
```

Common causes:
- **Low memory** — MySQL 8 needs ~512MB+. Use a **2 GB** Lightsail plan (or add swap).
- **Bad `.env` passwords** — avoid `#`, `"`, `'`, spaces, or `$` in passwords.
- **Corrupt volume after a crashed first boot** — `docker compose down -v && docker compose up -d`
