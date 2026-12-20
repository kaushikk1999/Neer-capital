# Deploying to AWS Lightsail

One 2 GB Lightsail server runs Caddy (HTTPS), the website and the worker in
Docker. MySQL is a Lightsail managed database. Files stay on Cloudflare R2.
Railway's config is untouched, so it remains available as a fallback.

## 1. Back up Railway first

Use a MySQL 8 client. The dump must include `_prisma_migrations`, so dump the
whole database. `-p` prompts for the password.

```bash
mysqldump --single-transaction --no-tablespaces --set-gtid-purged=OFF -h RAILWAY_HOST -P RAILWAY_PORT -u RAILWAY_USER -p RAILWAY_DB > neer-backup.sql
```

Also save every Railway variable for the web and worker services. If
`STORAGE_PROVIDER` is not `r2`, copy the files off the Railway volume too.

## 2. Create the AWS resources (Mumbai, ap-south-1)

- Lightsail server: Ubuntu 24.04, 2 GB plan, with a static IP attached.
- Firewall: allow TCP 22, 80, 443 and UDP 443. GitHub's deploy runners have no
  fixed IP, so port 22 stays open; keep SSH key-only (Lightsail's default).
- Lightsail database: MySQL 8, 1 GB Standard plan, database name `neer`, same
  region, public mode off. Check the dump size against the plan's 40 GB disk.

## 3. Prepare the server

```bash
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker ubuntu
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
sudo install -d -o ubuntu -g ubuntu /opt/neer
```

Copy `deploy/env.example` to `/opt/neer/.env`, fill it in, then
`chmod 600 /opt/neer/.env`.

## 4. Restore the database

Copy the dump to the server, then run this there (install `mysql-client` first):

```bash
mysql -h DB_ENDPOINT -u USER -p neer < neer-backup.sql
```

Do not run the seed script; the restored data already has the admins.

## 5. Configure GitHub

Secrets: `LIGHTSAIL_HOST` (static IP), `LIGHTSAIL_SSH_KEY` (private key),
`LIGHTSAIL_KNOWN_HOSTS` (output of `ssh-keyscan STATIC_IP`, compared with the
host key shown on the server).

Variables: `NEXT_PUBLIC_SITE_URL=https://www.neercapital.com`, plus the two
`NEXT_PUBLIC_FEEDBACK_FORM_*` values if Railway has them.

## 6. Deploy to a test hostname

1. In Cloudflare, point `aws.neercapital.com` at the static IP, **DNS only**.
   (With the proxy on, every visitor would share Cloudflare's IPs in the login
   rate limits.)
2. In Google Cloud, add the redirect URI
   `https://aws.neercapital.com/api/auth/callback/google`.
3. Run the "Deploy to AWS Lightsail" workflow. GitHub shows it only once the
   workflow file is on `main`.
4. Check `/api/health/ready`, then password and Google login, a PDF upload
   through to a finished analysis, a report page, and its video.

Stop the Railway worker before testing if both use the same R2 bucket or
database.

## 7. Cut over

1. Stop the Railway services, take a fresh dump, and restore it as in step 4.
   Skip this if Railway has had no writes since the first dump.
2. In `/opt/neer/.env` set `SITE_ADDRESSES=neercapital.com, www.neercapital.com`
   and `AUTH_URL=https://www.neercapital.com`.
3. Point both DNS records at the static IP, DNS only.
4. Re-run the workflow. Caddy gets the certificates once DNS resolves.
5. Keep Railway's database until the new site has been stable for a week or two.

## Day to day

- Roll back: `/opt/neer/deploy.sh IMAGE_WITH_OLD_TAG`. The server keeps about a
  week of images; for older ones run `docker login ghcr.io` first.
- Logs: `cd /opt/neer && IMAGE=$(cat current-image) docker compose logs -f web worker`
- The managed database keeps 7 days of automatic backups.
