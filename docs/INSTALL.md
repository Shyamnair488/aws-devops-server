# Installation guide (AWS EC2)

## 1. Launch the server

1. Open **AWS Console > EC2 > Launch instance**.
2. Name: `devops-server`.
3. AMI: **Amazon Linux 2023**, architecture **x86_64**.
4. Instance type: **t3.large** or larger.
5. Key pair: create one and download the `.pem` file.
6. Storage: **50 GB gp3**. The default 8 GB is too small.
7. Security group: add the ports below with source **My IP**.

| Port | Used by |
|---|---|
| 22 | SSH |
| 80 | Nginx |
| 3000 | Grafana |
| 8080 | Jenkins |
| 9000 | SonarQube |
| 9090 | Prometheus |
| 9100 | Node Exporter |

## 2. Connect

```bash
chmod 400 your-key.pem
ssh -i your-key.pem ec2-user@<EC2-PUBLIC-IP>
```

## 3. Install: choose one method

### Method A: Git clone

```bash
sudo yum install -y git
git clone https://github.com/<YOUR-USERNAME>/aws-devops-server.git
cd aws-devops-server
bash install-all.sh
```

### Method B: nano

```bash
nano install-all.sh
```

Paste the full contents of `install-all.sh`. Press `Ctrl+O`, `Enter`, `Ctrl+X`, then run:

```bash
bash install-all.sh
```

### Method C: Bootstrap (EC2 user data)

The server installs everything on first boot. While launching, open **Advanced details > User data**.

Either paste the whole `install-all.sh` (keep `#!/usr/bin/env bash` as the first line), or, if your repository is **public**, paste this:

```bash
#!/bin/bash
yum install -y git
git clone https://github.com/<YOUR-USERNAME>/aws-devops-server.git /opt/aws-devops-server
bash /opt/aws-devops-server/install-all.sh
```

User data is limited to 16 KB and runs on the first boot only. Watch progress after connecting:

```bash
sudo tail -f /var/log/devops-install.log
```

If `validate.sh` is not on the server (pasted user data), copy it over or clone the repository.

### Method D: One tool at a time

See [scripts/README.md](../scripts/README.md).

## 4. Validate

```bash
bash validate.sh
```

Every line should say `PASS`. Then log out and log in again to use `docker` without `sudo`.

## 5. Troubleshooting

| Problem | Fix |
|---|---|
| Disk too small | EC2 > Volumes > Modify volume to 50 GB, then run the script again |
| A step failed | Read the "why ... failed" lines, fix, run again |
| SonarQube down | Wait 5 minutes, then `sudo tail -n 50 /opt/sonarqube/logs/*.log` |
| Any service down | `sudo journalctl -u <service> -n 50` |
| Docker permission denied | Log out and log in again |
| Browser cannot connect | Check the security group. Your own IP may have changed |
