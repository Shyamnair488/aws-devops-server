# AWS DevOps Server

Install a complete DevOps practice server on **one AWS EC2 instance** (Amazon Linux 2023) with one command.

```bash
bash install-all.sh
```

## Architecture

```mermaid
flowchart LR
  Dev[Developer] -->|git push| GitHub
  GitHub --> Jenkins
  subgraph EC2[AWS EC2: Amazon Linux 2023]
    Jenkins --> Maven
    Jenkins --> SonarQube
    Jenkins --> Docker
    SonarQube --> PostgreSQL
    NodeExporter[Node Exporter] --> Prometheus
    Prometheus --> Grafana
  end
```

The diagram shows a typical pipeline. You create the Jenkins job and connect it to GitHub yourself.

## Tools

| Area | Tools |
|---|---|
| Build | Git, Java 21, Maven, Node.js |
| Containers | Docker, Compose, Buildx |
| CI and quality | Jenkins, SonarQube, SonarScanner |
| Monitoring | **Node Exporter**, Prometheus, Grafana |
| Data and web | PostgreSQL, MariaDB, SQLite, Redis, Nginx |
| Cloud | AWS CLI, Terraform, Ansible, kubectl, Helm, eksctl |
| Security | Trivy |

kubectl, Helm and eksctl are client tools. No Kubernetes cluster is created.

## Requirements

Amazon Linux 2023 (x86_64), t3.large or larger, 50 GB disk.

## Documentation

- [Installation guide](docs/INSTALL.md): git clone, nano, or bootstrap (user data)
- [Step-by-step scripts](scripts/README.md): one script per tool
- [Logins and passwords](docs/CREDENTIALS.md)

## Validate

```bash
bash validate.sh
```

## Service URLs and first login

| Service | URL | Login |
|---|---|---|
| Jenkins | `http://<IP>:8080` | `sudo cat /var/lib/jenkins/secrets/initialAdminPassword` |
| SonarQube | `http://<IP>:9000` | `admin` / `admin` |
| Grafana | `http://<IP>:3000` | `admin` / `admin` |
| Prometheus | `http://<IP>:9090` | none |
| Node Exporter | `http://<IP>:9100/metrics` | none |
| Nginx | `http://<IP>` | none |

SonarQube database password: `sudo cat /root/devops-credentials.txt`

## Node Exporter

Node Exporter collects CPU, memory, disk and network metrics. It runs as a system service on port 9100, and Prometheus already scrapes it.

```bash
systemctl status node_exporter
curl -s http://localhost:9100/metrics | head
```

In Grafana, go to **Dashboards > New > Import**, enter `1860` and select Prometheus.

## Notes

- Change the default passwords immediately.
- Allow ports from **My IP** only. Prometheus and Node Exporter have no login.
- Stop the instance when you are not using it to save compute cost. Storage is still billed, and the public IP changes unless you use an Elastic IP.
- This is a learning setup. For production, use separate servers, HTTPS and backups.

## Repository layout

```text
aws-devops-server/
├── README.md
├── install-all.sh
├── validate.sh
├── docs/
│   ├── INSTALL.md
│   └── CREDENTIALS.md
└── scripts/
    ├── README.md
    └── 01-base.sh ... 17-trivy.sh
```

## Publish to your GitHub

Create an empty repository named `aws-devops-server`, then run this inside the project folder:

```bash
git init
git add .
git commit -m "AWS DevOps server installer"
git branch -M main
git remote add origin https://github.com/<YOUR-USERNAME>/aws-devops-server.git
git push -u origin main
```
