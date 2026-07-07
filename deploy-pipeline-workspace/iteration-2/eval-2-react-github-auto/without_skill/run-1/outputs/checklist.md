# สรุป Deploy Pipeline — React (Vite, Node 20) → VM ผ่าน Docker

ไฟล์ทั้งหมดถูกสร้างไว้ในโครงสร้างเดียวกับที่ควรวางในรีโป (repo-relative) ดังนี้:

```
Dockerfile
.dockerignore
nginx/app.nginx.conf          # nginx ที่ build เข้าไปใน image (serve static + SPA fallback)
docker-compose.yml            # ใช้บน VM ที่ /opt/webapp/docker-compose.yml
deploy/setup-vm.sh            # สคริปต์ setup VM ครั้งแรก
deploy/nginx-host.conf        # ตัวอย่าง nginx (host) reverse proxy สำหรับ app.example.com
.github/workflows/deploy.yml  # GitHub Actions: build image -> push GHCR -> ssh deploy
checklist.md                  # ไฟล์นี้
```

## สมมติฐานที่ใช้ (ไม่ได้ระบุมาในโจทย์)

- ชื่อแอป/อิมเมจ: `webapp`, ยังไม่มี Dockerfile ในรีโป → สร้างใหม่แบบ multi-stage (build ด้วย `node:20-alpine`, serve ด้วย `nginx:1.27-alpine`)
- Container registry: ใช้ **GitHub Container Registry (ghcr.io)** เพราะอยู่ในระบบ GitHub อยู่แล้ว ไม่ต้องเพิ่ม credential ภายนอก (ใช้ `GITHUB_TOKEN` ในการ login/push อัตโนมัติ)
- Container ของ React app จะ bind กับ `127.0.0.1:3000` บน VM เท่านั้น (ไม่เปิดสู่ public โดยตรง) — ทราฟฟิกภายนอกเข้าเว็บผ่าน nginx (host) ที่ทำ reverse proxy + TLS termination อีกที
- Backend API เดิมที่รันอยู่แล้วบน VM พอร์ต 8080 → ตั้งค่า nginx (host) ให้ proxy เส้นทาง `/api/` ไปที่ `127.0.0.1:8080` ให้อัตโนมัติ (ฝั่ง frontend เรียก `/api/...` บนโดเมนเดียวกัน ไม่ต้องยุ่งกับ CORS) ปรับ path ได้ถ้า backend จริงใช้ prefix อื่น
- ไม่มี test stage ตามที่ระบุ — workflow มีแค่ build image → push → deploy
- เก็บ image 5 เวอร์ชันล่าสุดต่อรีโปบน VM หลัง deploy ทุกครั้งจะลบเวอร์ชันเก่ากว่านั้นทิ้งอัตโนมัติ (ไม่ยุ่งกับ dangling layer อื่น ๆ ที่ `docker image prune -f` จัดการอยู่แล้ว)
- ใช้ `docker compose` (compose plugin v2) ในการรันคอนเทนเนอร์บน VM เพื่อให้จัดการ restart policy / healthcheck ง่ายกว่า `docker run` ตรง ๆ
- Certbot email ใน `deploy/setup-vm.sh` ใส่ placeholder `admin@example.com` ไว้ — **ต้องแก้เป็นอีเมลจริงก่อนรัน**
- GHCR image name ใน `deploy/setup-vm.sh` ใส่ placeholder `ghcr.io/OWNER/webapp` — **ต้องแก้ OWNER เป็นชื่อ GitHub org/user จริง**

## สิ่งที่ต้องทำเอง (Manual, ครั้งเดียว)

### 1. เตรียม DNS
ชี้ A record ของ `app.example.com` ไปที่ IP `198.51.100.5` ให้เรียบร้อย **ก่อน**รัน `setup-vm.sh` (certbot ต้อง verify domain ผ่าน HTTP)

### 2. รัน setup-vm.sh บน VM
```bash
scp deploy/setup-vm.sh ubuntu@198.51.100.5:~/
ssh ubuntu@198.51.100.5
sudo bash setup-vm.sh
```
สคริปต์นี้จะ:
- ติดตั้ง Docker Engine + compose plugin, เพิ่ม `ubuntu` เข้ากลุ่ม docker
- ติดตั้ง nginx, certbot (python3-certbot-nginx)
- ตั้งค่า UFW: เปิดเฉพาะ OpenSSH (22) และ Nginx Full (80/443) แล้ว enable firewall
- สร้าง nginx site `app.example.com` (reverse proxy ไปที่ container port 3000 และ backend port 8080 ที่ `/api/`)
- ขอใบรับรอง TLS ด้วย certbot (auto redirect http→https) และเปิด renew timer
- สร้างโฟลเดอร์ `/opt/webapp` พร้อม `docker-compose.yml` และ `.env` เริ่มต้น ให้ CI มา pull/update ทับได้เลย

**แก้ค่าที่ต้องปรับก่อนรัน** ในไฟล์ `deploy/setup-vm.sh`:
- `CERTBOT_EMAIL` → อีเมลจริงสำหรับแจ้งเตือน cert หมดอายุ
- `GHCR_IMAGE` → `ghcr.io/<GITHUB_ORG_หรือ_USER>/webapp`

หลังรันสคริปต์ ให้ logout/login ใหม่ (หรือ `newgrp docker`) เพื่อให้สิทธิ์ docker group มีผล

### 3. ตั้งค่า GitHub Secrets (Settings → Secrets and variables → Actions)
| Secret | ค่า |
|---|---|
| `VM_HOST` | `198.51.100.5` |
| `VM_USER` | `ubuntu` |
| `VM_SSH_KEY` | private key (PEM) ของ SSH keypair ที่ public key ถูกใส่ไว้ใน `~/.ssh/authorized_keys` ของ user `ubuntu` บน VM แล้ว |

ไม่ต้องสร้าง secret เพิ่มสำหรับ registry — workflow ใช้ `GITHUB_TOKEN` ที่ GitHub Actions ออกให้อัตโนมัติทั้งฝั่ง build (push ขึ้น GHCR) และฝั่ง deploy (ให้ VM login ghcr.io ชั่วคราวตอน deploy)

### 4. ตรวจสอบ visibility ของ GHCR package
Package image ที่ push ครั้งแรกจะเป็น **private** โดยดีฟอลต์ ให้เลือกอย่างใดอย่างหนึ่ง:
- ไปที่ GitHub → Packages → `webapp` → Package settings → เปลี่ยนเป็น public, หรือ
- ปล่อยเป็น private ก็ได้ เพราะ workflow login ghcr.io บน VM ด้วย `GITHUB_TOKEN` ทุกครั้งที่ deploy อยู่แล้ว (ใช้ได้เฉพาะตอน job รันอยู่ ซึ่งพอสำหรับ pull ตอน deploy)

### 5. push ขึ้น main
เมื่อ push เข้า branch `main` ปกติ workflow `.github/workflows/deploy.yml` จะ:
1. Build image จาก `Dockerfile` (multi-stage: `npm ci` → `npm run build` → serve ด้วย nginx)
2. Push ขึ้น `ghcr.io/<owner>/webapp` สอง tag: `<git-sha สั้น>` และ `latest`
3. SSH เข้า VM, เขียน `/opt/webapp/.env` ให้ชี้ image/tag ใหม่, `docker compose pull && docker compose up -d`
4. ลบ image เก่าที่เกิน 5 เวอร์ชันล่าสุดออกจาก VM (`docker rmi` + `docker image prune -f`)

## ทดสอบหลัง deploy ครั้งแรก

```bash
curl -I https://app.example.com/          # ต้องได้ 200 จาก React app
curl -I https://app.example.com/api/...   # ต้อง proxy ไปที่ backend :8080 ได้
ssh ubuntu@198.51.100.5 'docker ps'       # เห็น container "webapp" running/healthy
ssh ubuntu@198.51.100.5 'docker images ghcr.io/<owner>/webapp'  # เหลือไม่เกิน 5 tag
```

## ข้อควรระวัง / สิ่งที่อาจต้องปรับเพิ่มตามหน้างานจริง

- ถ้า backend API จริงไม่ได้ mount ที่ path prefix `/api/` ให้แก้ location block ใน `deploy/nginx-host.conf` และในสคริปต์ `setup-vm.sh` ให้ตรงกัน
- ถ้าต้องการ rollback เร็ว ๆ สามารถ SSH เข้า VM แล้วแก้ `/opt/webapp/.env` ให้ชี้ tag เก่า (sha สั้นของ commit ก่อนหน้า ซึ่งยังอยู่ใน registry/local เพราะเก็บ 5 เวอร์ชันล่าสุด) แล้ว `docker compose up -d` ใหม่ได้ทันที
- สคริปต์ `setup-vm.sh` รันซ้ำได้ปลอดภัย ยกเว้นขั้นตอน certbot ที่ตัว certbot เองจัดการ idempotency อยู่แล้ว
- Firewall เปิดเฉพาะ 22/80/443 — พอร์ต 3000 (container) และ 8080 (backend) ไม่เปิดสู่ภายนอก เข้าถึงได้ผ่าน nginx reverse proxy เท่านั้น ปลอดภัยกว่าการเปิดตรง
