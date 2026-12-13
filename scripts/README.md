# Step-by-step scripts

Run from the repository root, in number order, on Amazon Linux 2023 (x86_64). Each script can be run again.

| Script | Installs | Run first |
|---|---|---|
| `01-base.sh` | Base tools, disk check, swap | none |
| `02-java-maven.sh` | Java 21 and Maven | 01 |
| `03-docker.sh` | Docker, Compose, Buildx | 01 |
| `04-nginx.sh` | Nginx | 01 |
| `05-postgresql.sh` | PostgreSQL 17 | 01 |
| `06-mariadb-sqlite.sh` | MariaDB and SQLite | 01 |
| `07-redis.sh` | Redis 6 | 01 |
| `08-jenkins.sh` | Jenkins | 01, 02, 03 |
| `09-sonarqube.sh` | SonarQube | 01, 02, 05 |
| `10-sonar-scanner.sh` | SonarScanner | 01, 02 |
| `11-node-exporter.sh` | Node Exporter | 01 |
| `12-prometheus.sh` | Prometheus | 01 |
| `13-grafana.sh` | Grafana | 01, 12 |
| `14-terraform-ansible.sh` | Terraform and Ansible | 01 |
| `15-nodejs.sh` | Node.js | 01 |
| `16-kubernetes-tools.sh` | kubectl, Helm, eksctl | 01 |
| `17-trivy.sh` | Trivy | 01 |

```bash
bash scripts/01-base.sh
bash scripts/02-java-maven.sh
```
