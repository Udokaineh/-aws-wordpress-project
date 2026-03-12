# Architecture Document
## Two-Tier Dockerized WordPress Deployment on AWS

---

## 1. System Diagram

Below is a description of how all the components connect:

```
                        INTERNET
                           │
                           │  HTTP (port 80)
                           ▼
                   ┌───────────────┐
                   │  EC2 Instance │  (Ubuntu Server, t2.micro)
                   │               │
                   │  ┌─────────────────────────────────┐
                   │  │        Docker Engine             │
                   │  │                                  │
                   │  │  ┌─────────────┐                 │
                   │  │  │  WordPress  │  port 80:80     │
                   │  │  │  container  │◄────────────────┼── User's browser
                   │  │  └──────┬──────┘                 │
                   │  │         │ wordpress-network       │
                   │  │         │ (internal only)         │
                   │  │  ┌──────▼──────┐                 │
                   │  │  │    MySQL    │  port 3306       │
                   │  │  │  container  │  (not exposed)   │
                   │  │  └──────┬──────┘                 │
                   │  └─────────┼───────────────────────-┘
                   │            │ volume mount
                   │     ┌──────▼──────┐
                   │     │  EBS Volume │  /mnt/mysql-data
                   │     │  (8 GiB)    │
                   │     └─────────────┘
                   └───────────────┘
                           │
                           │ aws s3 cp (backup.sh)
                           ▼
                   ┌───────────────┐
                   │   S3 Bucket   │  (wordpress-backup-*)
                   │               │  timestamped .sql files
                   └───────────────┘
```

**How a user request flows through the system:**
1. A user types the EC2 public IP into their browser
2. The request hits port 80 on the EC2 instance
3. Docker forwards it into the WordPress container
4. WordPress queries MySQL through the internal Docker network
5. MySQL reads and writes data to the EBS volume
6. WordPress sends the response back to the user's browser

---

## 2. Why EBS for MySQL Instead of Container Storage

By default, data written inside a Docker container is stored in the
container's own writable layer. This means if the container is stopped,
removed, or recreated, all that data is permanently gone.

For a WordPress site this would be catastrophic — every post, page, user
account, and setting lives in the MySQL database. Losing the container
would mean losing the entire website.

An EBS (Elastic Block Store) volume solves this by giving us a persistent
disk that exists independently of any container or even the EC2 instance
itself. The MySQL container writes data to `/var/lib/mysql` inside the
container, but we map that path to `/mnt/mysql-data` on the EBS volume.
The container is just a middleman — the actual data lives on the EBS disk.

**What this means practically:**
- Stop and restart the MySQL container → data survives
- Delete and recreate the MySQL container → data survives
- Reboot the EC2 instance → data survives (as long as we make the mount
  permanent in /etc/fstab, which is a production hardening step)
- EBS volume itself is deleted → data is lost (this is why we back up to S3)

---

## 3. Security Group Decisions

The security group `wordpress-sg` was configured with two inbound rules:

| Port | Protocol | Source    | Reason |
|------|----------|-----------|--------|
| 22   | SSH      | 0.0.0.0/0 | Allows terminal access to manage the server |
| 80   | HTTP     | 0.0.0.0/0 | Allows users to access the WordPress site |

**Why only these two ports?**
Every closed port is one less way for an attacker to reach the server.
MySQL runs on port 3306, but that port is deliberately not opened in the
security group. MySQL only needs to be reachable by WordPress, and since
both run on the same Docker network inside the same EC2 instance, they
communicate internally without needing to go through the internet at all.

**Known security risks with this configuration:**

- **SSH open to the world (0.0.0.0/0):** Anyone on the internet can
  attempt to connect on port 22. We are protected by the private key
  requirement, but a more secure approach would be to restrict SSH access
  to a specific IP address — for example, your own home IP. This is called
  IP whitelisting.

- **HTTP instead of HTTPS:** Port 80 serves unencrypted traffic. In a
  production deployment, we would open port 443 and configure an SSL
  certificate (using a tool like Let's Encrypt) so that all data between
  the user and the server is encrypted. For this assessment, HTTP on
  port 80 is acceptable.

- **No rate limiting or firewall rules:** A production server would have
  tools like fail2ban to block repeated failed login attempts.

---

## 4. What Would Survive an EC2 Crash?

If the EC2 instance crashed or was terminated right now, here is what
would happen to each component:

| Component | What happens | Why |
|-----------|-------------|-----|
| EBS Volume | **Survives** | EBS volumes exist independently of EC2 instances. The volume can be detached and reattached to a new instance. |
| S3 Backups | **Survives** | S3 is completely separate from EC2. Backup files stay in S3 regardless of what happens to the instance. |
| MySQL data | **Survives** | Because it is stored on the EBS volume, not inside the container. |
| WordPress files | **Lost** | WordPress itself is a container running from a Docker image. The image can be re-pulled, but any custom uploads or theme changes stored inside the container (not in the database) would be lost. |
| Running containers | **Lost** | The containers stop when the instance stops. They restart when the instance comes back up because of `restart: unless-stopped`. |
| The EC2 instance itself | **Recoverable** | We can launch a new instance, run provision.sh, reattach the EBS volume, and redeploy with docker compose up. This is exactly why provision.sh exists. |

**The most important takeaway:** The database data is safe because of EBS.
The biggest gap is WordPress uploaded media files (images etc.) — in
production these would also need to be stored somewhere persistent, such
as an S3 bucket mounted to the container.

---
## 5. Scaling to 100x More Users

Currently, this deployment is a single EC2 instance running two containers.
If traffic increased 100 times, the following would likely break first:

- The t2.micro instance would run out of CPU and memory
- A single instance means any maintenance or crash takes the whole site down
- MySQL on a single server becomes a bottleneck under heavy read traffic

---

## 6. Why Docker Compose Instead of Running Containers Manually

We could have started each container with a long `docker run` command, but
Docker Compose gives us several advantages:

- Both services are defined in one readable file
- Starting the entire application is a single command: `docker compose up -d`
- Dependencies are declared (`wordpress` waits for `mysql`)
- The internal network is created automatically
- Environment variables are cleanly separated into the `.env` file

This also means if we tear down the server and rebuild it (which is exactly
what would happen in a crash recovery), we run provision.sh once and then
`docker compose up -d` and the entire application is back online.
