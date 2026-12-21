# Run WProofreader Server and Admin-panel with Docker Compose

This folder provides a self-contained Docker Compose setup for running
WProofreader Server, Admin-panel (On-Prem), and MySQL on a single host. There
is no build step, and you do not need any other files from this repository.

This setup is a good fit for evaluation, demonstrations, and small installations.
For a resilient production deployment, use an architecture with regular backups,
a reverse proxy or load balancer, a managed database, and multiple Admin-panel
instances.

## Contents

- [What the stack includes](#what-the-stack-includes)
- [Before you begin](#before-you-begin)
- [Configure the stack](#configure-the-stack)
- [Start the stack](#start-the-stack)
  - [Create the first administrator](#create-the-first-administrator)
  - [Verify WProofreader Server](#verify-wproofreader-server)
- [Day-to-day operations](#day-to-day-operations)
  - [Admin-panel operator commands](#admin-panel-operator-commands)
- [Upgrade the stack](#upgrade-the-stack)
- [HTTPS and public hostnames](#https-and-public-hostnames)
- [Change a database password](#change-a-database-password)
- [Troubleshooting](#troubleshooting)
  - [WProofreader Server rejects requests with "License is absent"](#wproofreader-server-rejects-requests-with-license-is-absent)
  - [db-manager exits with code 1](#db-manager-exits-with-code-1)
  - [Admin-panel remains `starting` or becomes `unhealthy`](#admin-panel-remains-starting-or-becomes-unhealthy)
  - [Invitations are not sent, or a job never completes](#invitations-are-not-sent-or-a-job-never-completes)
  - [A port is already in use](#a-port-is-already-in-use)
  - [The setup token is invalid or expired](#the-setup-token-is-invalid-or-expired)
  - [Start again from an empty installation](#start-again-from-an-empty-installation)

## What the stack includes

| Service | Image | What it does |
| --- | --- | --- |
| `mysql` | `mysql:8.4` | Stores two databases: `admin_panel_db` for Admin-panel and `cloud_service` for WProofreader Server. |
| `db-manager` | `webspellchecker/db-manager` | Runs once at startup to create `cloud_service`, apply its schema and seed data, and create the `appserver` and `app_service` database users. It exits when finished. |
| `appserver` | `webspellchecker/wproofreader` | Runs WProofreader Server with its database provider enabled. |
| `admin-panel` | `webspellchecker/admin-panel` | Runs the Admin-panel web application. It applies its own database migrations during startup. |
| `admin-panel-worker` | `webspellchecker/admin-panel` | Runs the queue worker: sends invitation e-mails and runs background jobs. |
| `admin-panel-scheduler` | `webspellchecker/admin-panel` | Runs the scheduler: the hourly `onprem:reconcile-services` maintenance. |

The three Admin-panel containers run the same image with the same settings; only
the web container runs the startup scripts and the migrations. Keep exactly one
scheduler: a second one would run every task twice.

Docker Compose starts the services in the required order:

1. MySQL starts and becomes healthy.
2. db-manager provisions the WProofreader database.
3. WProofreader Server and the Admin-panel web application start.
4. The Admin-panel worker and scheduler start once the web application is healthy.

If db-manager fails, the two application services do not start. This prevents
them from running against a missing or incomplete database schema.

## Before you begin

Make sure the host has:

- Docker Engine 24 or newer with the Compose plugin. Check with
  `docker compose version`.
- An [activated license](../../README.md#activated-license) (recommended) or a License ID.
- Enough memory for WProofreader Server. See the
  [hardware requirements](https://docs.wproofreader.com/deployment/installation-requirements/hardware-requirements).
- Free ports `8080` and `8081` on the loopback interface, unless you plan to
  change them in `.env`.

Run all commands in this guide from the `examples/admin-panel` directory.

## Configure the stack

1. Create your local environment file:

   ```bash
   cp .env.example .env
   ```

2. Generate an encryption key for Admin-panel:

   ```bash
   openssl rand -base64 32 | sed 's/^/base64:/'
   ```

   Copy the complete output, including the `base64:` prefix, into `APP_KEY` in
   `.env`. Keep this value safe and stable. Changing it later invalidates active
   sessions and existing invitation links.

3. Set the license and database passwords in `.env`.

   | Variable | Purpose |
   | --- | --- |
   | `WPR_LICENSE` | Activated license for this release (recommended). |
   | `LICENSE_TICKET_ID` | License ID for activation on startup. |
   | `MYSQL_ROOT_PASSWORD` | MySQL administrative password. |
   | `ADMIN_PANEL_DB_PASSWORD` | Password Admin-panel uses for `admin_panel_db`. |
   | `SERVICE_DB_PASSWORD` | Password Admin-panel uses for `cloud_service`. |
   | `APPSERVER_DB_PASSWORD` | Password WProofreader Server uses for `cloud_service`. |

   Set `WPR_LICENSE` or `LICENSE_TICKET_ID`. If both are set, `WPR_LICENSE`
   takes precedence. With `WPR_LICENSE`, set `WPROOFREADER_VERSION` to the release
   the license was issued for.

   Choose strong, unique database passwords before the first start. MySQL uses
   these values when it creates the data volume and does not automatically
   change existing accounts when `.env` changes later.

   Keep `.env` private. It contains credentials and must not be committed or
   shared in support bundles.

4. Review the image versions. `WPROOFREADER_VERSION` selects both the
   WProofreader Server and matching db-manager release. Normally these versions
   should remain aligned. Use `DB_MANAGER_VERSION` only when you intentionally
   need a different db-manager build.

   This Compose file requires Admin-panel 3.0.0 or newer. It uses the provisioning
   variable names introduced in 3.0.0 and runs the queue worker and scheduler as
   separate containers. Keep `ADMIN_PANEL_VERSION` on an explicit compatible tag;
   do not use this Compose file with an older Admin-panel image.

   If you were given image repositories other than the `webspellchecker`
   defaults, set `WPROOFREADER_IMAGE`, `DB_MANAGER_IMAGE`, or
   `ADMIN_PANEL_IMAGE` to the repository name without a tag, and log in to
   that registry before continuing.

5. Optional: change `ADMIN_PANEL_PORT`, `WPROOFREADER_PORT`, mail settings, or the
   public URLs. The defaults are suitable for local access.

6. Check the completed configuration for Compose errors:

   ```bash
   docker compose config --quiet
   ```

## Start the stack

Start all services in the background:

```bash
docker compose up -d
```

The first start may take several minutes while Docker downloads the images and
MySQL initializes its data directory.

Check progress, including the one-time db-manager container, with:

```bash
docker compose ps --all
```

When startup is complete:

- `mysql`, `appserver`, `admin-panel`, `admin-panel-worker`, and
  `admin-panel-scheduler` should be running and healthy.
- `db-manager` should show `Exited (0)`. This is expected: it is a one-time job,
  not a long-running service.

The applications are available at:

- Admin-panel: <http://localhost:8081>
- WProofreader Server: <http://localhost:8080/wscservice/>

If you changed either port in `.env`, use the new port in these URLs.

### Create the first administrator

Admin-panel generates a one-time setup link during its first startup.
Display it with:

```bash
docker compose logs admin-panel | grep -A1 'Setup URL'
```

Open the URL in a browser and create the first administrator account.

The setup token expires after 24 hours. If it is no longer visible in the logs,
you can read it from the container until setup is completed:

```bash
docker compose exec admin-panel \
  cat storage/app/onprem-setup-token
```

### Verify WProofreader Server

Check the status endpoint:

```bash
curl 'http://localhost:8080/wscservice/api?cmd=status'
```

A successful response confirms that WProofreader Server is reachable and
licensed. A `503` response with `License is absent` means the server has no
valid license. See [Troubleshooting](#troubleshooting). You can also review
the container state with `docker compose ps --all` and its logs with
`docker compose logs appserver`.

## Day-to-day operations

| Task | Command |
| --- | --- |
| Show all service state and health | `docker compose ps --all` |
| Follow all logs | `docker compose logs -f` |
| Follow one service | `docker compose logs -f admin-panel` |
| See invitation e-mails when `MAIL_MAILER=log` | `docker compose logs admin-panel-worker` |
| Stop the stack without removing containers | `docker compose stop` |
| Start stopped containers | `docker compose start` |
| Remove containers while keeping data | `docker compose down` |

> **Warning:** `docker compose down -v` permanently deletes the MySQL databases,
> Admin-panel storage, and WProofreader dictionaries. Use it only when you
> intentionally want to start again from an empty installation.

### Admin-panel operator commands

Run Artisan commands inside the Admin-panel container. For example, generate a
new setup token after the previous token expires:

```bash
docker compose exec admin-panel \
  php artisan app:setup-token --regenerate
```

Other useful commands include:

| Command | Purpose |
| --- | --- |
| `admin:create` | Create the first administrator from the command line. |
| `user:reset-password` | Reset a user's password. |
| `onprem:reconcile-services` | Repair product activations. The `admin-panel-scheduler` container also runs it every hour. |

Use the same pattern for each command:

```bash
docker compose exec admin-panel php artisan <command>
```

## Upgrade the stack

Always create a database backup before upgrading:

```bash
docker compose exec mysql \
  sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --all-databases' \
  > backup.sql
```

Confirm that `backup.sql` exists and is not empty before continuing.

Then:

1. Update `WPROOFREADER_VERSION` or `ADMIN_PANEL_VERSION` in `.env`. If you use an
   activated license and change `WPROOFREADER_VERSION`, get a new one for the new
   release and update `WPR_LICENSE` as well.
2. Download the new images and recreate the services:

   ```bash
   docker compose pull
   docker compose up -d
   ```

3. Check the service state and startup logs:

   ```bash
   docker compose ps --all
   docker compose logs db-manager admin-panel
   ```

db-manager applies the changesets included in the selected WProofreader release,
and Admin-panel applies its own migrations during startup. Changesets that have
already run are skipped, so running `docker compose up -d` again is safe.

Upgrading from an Admin-panel release before 3.0.0: that image ran the queue
worker and the scheduler inside the single `admin-panel` container. From 3.0.0
they are the `admin-panel-worker` and `admin-panel-scheduler` services in this
Compose file, so take the current `docker-compose.yml` together with the new
version. Without the two services, invitation e-mails stay queued and the hourly
maintenance does not run.

The reverse also applies: do not downgrade `ADMIN_PANEL_VERSION` below 3.0.0
while keeping this Compose file. Stop and remove the standalone worker and
scheduler containers, then restore the pre-3.0 Compose layout before starting
the older image. Otherwise migrations are disabled and the embedded and
standalone worker and scheduler processes run at the same time.

## HTTPS and public hostnames

The containers expose plain HTTP and bind to `127.0.0.1` by default. For any
deployment beyond a local evaluation, place a reverse proxy such as nginx,
Caddy, or Traefik in front of the stack and terminate TLS there. Keep the
loopback binding when the proxy runs on the same host. If your network design
requires another binding, change `BIND_ADDRESS` and restrict access with a
firewall or security group.

Set the public URLs in `.env` so Admin-panel generates correct links and the
browser reaches both services over HTTPS:

```bash
ADMIN_PANEL_URL=https://admin-panel.example.com
WPROOFREADER_URL=https://wproofreader.example.com/wscservice/api
PROXY_TYPE=generic
```

`PROXY_TYPE` also accepts `aws` and `cloudflare`. Use the same scheme for both
public URLs; browsers block mixed HTTP and HTTPS content. Admin-panel continues
to use the internal Compose network when communicating with WProofreader Server,
so its internal address does not need to change.

## Change a database password

Which steps you need depends on who owns the account.

`appserver` and `app_service` are managed by db-manager. Change
`APPSERVER_DB_PASSWORD` or `SERVICE_DB_PASSWORD` in `.env` and run:

```bash
docker compose up -d
```

db-manager runs again, sets the new password on the existing account, and
Compose recreates WProofreader Server and Admin-panel with the new value.

`admin_panel` and `root` are created by the MySQL image, which reads `.env`
only when the data volume is initialised. Changing them always takes the
manual steps: update MySQL first, then `.env`, then recreate the containers.

1. Open the MySQL client using the current root password:

   ```bash
   docker compose exec mysql \
     sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
   ```

2. At the `mysql>` prompt, change the account. For example:

   ```sql
   ALTER USER 'admin_panel'@'%'
     IDENTIFIED BY 'replace-with-new-password';
   ```

   The account-to-variable mapping is:

   | MySQL account | Host | Variable to update in `.env` |
   | --- | --- | --- |
   | `admin_panel` | `%` | `ADMIN_PANEL_DB_PASSWORD` |
   | `app_service` | `%` | `SERVICE_DB_PASSWORD` |
   | `appserver` | `%` | `APPSERVER_DB_PASSWORD` |
   | `root` | `localhost` and `%` | `MYSQL_ROOT_PASSWORD` |

   When rotating the root password, update both the `root@localhost` and
   `root@%` accounts before changing `MYSQL_ROOT_PASSWORD`.

3. Exit the MySQL client, update the corresponding value in `.env`, and apply
   the change:

   ```bash
   docker compose up -d
   docker compose ps --all
   ```

If a password contains a single quote, escape it correctly for SQL or rotate it
through your normal database administration tooling.

## Troubleshooting

### WProofreader Server rejects requests with "License is absent"

Check `WPR_LICENSE` or `LICENSE_TICKET_ID` in `.env`. If you use an
activated license, check that it matches the release and has not expired.
To use a License ID instead, leave `WPR_LICENSE` empty.

An invalid value is not caught at startup. WProofreader Server keeps running
without a license and the `appserver` container reports `healthy`, because the
health check only confirms that the process answers. Every API request is
rejected instead:

```bash
curl 'http://localhost:8080/wscservice/api?cmd=status'
```

```json
{
  "error": true,
  "is_critical": 0,
  "message": "License is absent. The license activation is required.",
  "command": "status"
}
```

If you use a License ID, check the logs for activation errors.

```bash
docker compose logs appserver | grep -i 'license'
```

```text
Error. The License Ticket ID 'XXXX' that you have entered is incorrect or invalid. Please recheck your Ticket and try again.
License is absent. The license activation is required.
```

Correct `WPR_LICENSE` or `LICENSE_TICKET_ID` in `.env` and recreate the container:

```bash
docker compose up -d appserver
```

Only activation with a License ID requires outbound access to the
WebSpellChecker license server. If traffic must go through a proxy, see the proxy
settings in the [main guide](../../README.md).

### db-manager exits with code 1

Read its logs first:

```bash
docker compose logs db-manager
```

Common causes are an incorrect `MYSQL_ROOT_PASSWORD`, mismatched image versions,
or MySQL taking longer than expected to initialize on a slow disk. After fixing
the cause, run `docker compose up -d` again.

### Admin-panel remains `starting` or becomes `unhealthy`

```bash
docker compose logs admin-panel
```

Admin-panel waits up to two minutes for MySQL and then runs its migrations. Any
database connection or migration error appears in this log. The worker and the
scheduler wait for the web container to become healthy, so they show `Created`
until then.

### Invitations are not sent, or a job never completes

Queued work is done by `admin-panel-worker`. Check that it is running and read
its log:

```bash
docker compose ps admin-panel-worker
docker compose logs admin-panel-worker
```

With `MAIL_MAILER=log` the invitation e-mail itself appears in that log.

### A port is already in use

Change `ADMIN_PANEL_PORT` or `WPROOFREADER_PORT` in `.env`, then run:

```bash
docker compose up -d
```

### The setup token is invalid or expired

Setup tokens expire after 24 hours. Generate a replacement:

```bash
docker compose exec admin-panel \
  php artisan app:setup-token --regenerate
```

### Start again from an empty installation

> **Warning:** The following command permanently removes both databases,
> WProofreader dictionaries, and Admin-panel storage.

```bash
docker compose down -v
docker compose up -d
```
