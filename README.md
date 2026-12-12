# Grafana Alloy for TrueNAS SCALE

A TrueNAS SCALE custom app (Docker Compose, 24.10 "Electric Eel" and later) that runs
[Grafana Alloy](https://grafana.com/docs/alloy/) and ships:

| Signal | Source | Destination | Loki/Prom labels |
|---|---|---|---|
| System metrics (CPU, memory, disks, **ZFS ARC**, network, temperatures, NVMe, PSI…) | host `/proc`, `/sys`, `/` | Prometheus (remote write) | `job="integrations/unix"` |
| Alloy self-metrics | Alloy | Prometheus | `job="alloy"` |
| Syslog | `/var/log/syslog`, `auth.log`, `kern.log` | Loki | `job="varlog"`, `filename`, `unit` (program name), `level` |
| TrueNAS UI / middleware | `middlewared.log`, `app_lifecycle.log`, `zettarepl.log`, nginx `access.log`/`error.log` | Loki | `job="varlog"`, `filename`, `level` |
| Docker logs (every TrueNAS app) | Docker socket | Loki | `job="docker"`, `platform="docker"`, `stack` (app name), `service_name`, `stream`, `level` |

Every series and stream also gets `host=<hostname>`, and metrics get `instance=<hostname>`,
both taken from the `hostname` setting (default: the TrueNAS hostname).

The labels follow common conventions (`job="integrations/unix"` for node metrics,
`service_name`/`stack` for containers, journald level keywords), so the same queries
and dashboards work alongside Alloy on other Linux and Docker hosts. `level` is always one of the journald keywords
(`emerg alert crit err warning notice info debug`), detected from the log text.

## Files

| File | Purpose |
|---|---|
| `truenas-alloy.yaml` | **The app.** Paste it into TrueNAS. Generated, with the Alloy config embedded. |
| `config.alloy` | The Alloy pipeline (edit this). |
| `src/compose.template.yaml` | Compose template (edit this). |
| `build.sh` | Regenerates `truenas-alloy.yaml` after edits (validates the config if `alloy` is installed). |

## Prerequisites

- **Loki** reachable from the NAS, push endpoint `http://<loki>:3100/loki/api/v1/push`.
- **Prometheus** with the remote write receiver enabled: start it with
  `--web.enable-remote-write-receiver`. Endpoint: `http://<prometheus>:9090/api/v1/write`.
  (Mimir, Grafana Cloud, VictoriaMetrics `/api/v1/write` work too.)

## Install

1. Set your endpoints in the `x-settings` block at the top of `truenas-alloy.yaml`:
   ```yaml
   x-settings:
     loki_url: &loki_url "http://loki.lan:3100/loki/api/v1/push"
     prometheus_url: &prometheus_url "http://prometheus.lan:9090/api/v1/write"
     hostname: &hostname ""   # optional, defaults to the NAS hostname
     image: &image "grafana/alloy:v1.22.1"
   ```
   Change only the quoted values and keep the `&name` markers: the service's
   environment refers to them. Use full URLs, including the `/loki/api/v1/push` and
   `/api/v1/write` paths. `https://` works too. To run another Alloy version, change the
   tag in `image` (see [Alloy releases](https://github.com/grafana/alloy/releases)).
2. TrueNAS UI → **Apps** → **Discover Apps** → **⋮** → **Install via YAML**.
3. Name it `alloy`, paste the file, **Save**. The name must be lowercase letters, digits
   and hyphens only, starting with a letter (e.g. `alloy` or `grafana-alloy`, not
   `Alloy` or `grafana_alloy`), otherwise TrueNAS rejects it with
   `app_name: String should match pattern '^[a-z]([-a-z0-9]*[a-z0-9])?$'`.
4. Open `http://<truenas-ip>:12345` — the Alloy UI shows every component and its health.

To change the URLs later: **Apps → alloy → Edit**, change `x-settings` at the top (URLs, hostname or image tag), save. The app restarts with the new values.

## Check that data arrives

Prometheus:
```promql
up{job="integrations/unix", host="truenas"}
node_zfs_arc_size{host="truenas"}
rate(node_network_receive_bytes_total{host="truenas"}[5m])
```

Loki:
```logql
{host="truenas", job="varlog", filename="/var/log/syslog"}
{host="truenas", filename="/var/log/middlewared.log", level=~"err|warning"}
{host="truenas", filename="/var/log/nginx/access.log"}
{host="truenas", job="docker", stack="jellyfin"}
```

Dashboards: the community **Node Exporter Full** dashboard (Grafana ID `1860`) works
with these metrics (pick `job=integrations/unix`).

## Design notes

- **Runs as root, host network, read-only host mounts.** Root is needed for `/var/log`
  and the Docker socket. Host networking gives real interface metrics and the real
  hostname. All host paths are mounted read-only; nothing on the NAS is modified.
- **Mounting the Docker socket gives the container control of Docker** (equivalent to
  root on the host). It is mounted `:ro`, but that does not limit API calls. Remove
  that volume and the `discovery.docker` / `loki.source.docker` blocks if you don't want
  container logs.
- **No backfill:** file logs are tailed from the end on first start, so old history
  isn't pushed (Loki would reject entries older than a week anyway). Read positions are
  kept in the `alloy_data` volume, so restarts and upgrades don't lose or duplicate lines.
- **Middleware tracebacks** are joined into a single log entry (multiline stage).
- **Pool filesystems** under `/mnt` are included in filesystem metrics; Docker overlay
  and `.ix-apps` internals are excluded. ZFS pool health/capacity beyond ARC stats isn't
  in node_exporter. Add a `zfs_exporter` app if you need per-dataset metrics.
- **Prefer scraping over remote write?** Remove `prometheus.remote_write` and point
  Prometheus at
  `http://<truenas>:12345/api/v0/component/prometheus.exporter.unix.host/metrics`.
- **Auth / multi-tenant Loki:** uncomment the `basic_auth` / `tenant_id` blocks in
  `config.alloy`, add the matching env vars to the template, and run `./build.sh`.

## Development

```sh
# edit config.alloy and/or src/compose.template.yaml, then:
./build.sh
```

## License

[GNU Lesser General Public License v3.0](COPYING.LESSER) (LGPL-3.0-only).
The LGPL is a set of additional permissions on top of the
[GNU General Public License v3.0](COPYING), so both texts are included.
