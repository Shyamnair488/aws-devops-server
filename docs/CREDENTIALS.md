# Logins and passwords

**Never commit real passwords, tokens or `.pem` keys to GitHub.** This page lists only defaults and where to find generated values.

| Service | Username | Password |
|---|---|---|
| Jenkins | `admin` (first unlock) | `sudo cat /var/lib/jenkins/secrets/initialAdminPassword` |
| SonarQube | `admin` | `admin`, must be changed at first login |
| Grafana | `admin` | `admin`, change at first login |
| PostgreSQL (SonarQube database) | `sonar` | Random: `sudo cat /root/devops-credentials.txt` |
| PostgreSQL (admin) | `postgres` | None, use `sudo -u postgres psql` |
| MariaDB (admin) | `root` | None, use `sudo mariadb` |
| Redis | none | No password, local connections only by default |
| Prometheus | none | No login |
| Node Exporter | none | No login |
| Nginx | none | No login |

## Change or reset a password

```bash
# Grafana
sudo grafana cli admin reset-admin-password 'YOUR_NEW_PASSWORD'

# MariaDB hardening
sudo mariadb-secure-installation
```

SonarQube: **My Account > Security > Change password**. Jenkins: click your username, then **Security**.
