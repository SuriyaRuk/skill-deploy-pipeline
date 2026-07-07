# แผนสร้าง Skill: `deploy-pipeline`

Skill สำหรับให้ Claude ช่วย setup CI/CD pipeline deploy งานขึ้น VM (public IP) โดยตัว skill จะ**สัมภาษณ์ผู้ใช้ก่อน** แล้ว generate ไฟล์ pipeline + deploy script ให้ครบ

## 1. ขอบเขต

| หัวข้อ | รองรับ |
|---|---|
| App type | Java Spring Boot (JAR/systemd หรือ container), React (build เป็น static HTML เสิร์ฟด้วย nginx) |
| Git platform | GitHub Actions, GitLab CI (หรือใช้คู่กันแบบ mirror) |
| Deploy method | 1) SSH + deploy script, 2) Docker (build → registry → VM pull), 3) Self-hosted runner บน VM |
| ปลายทาง | VM Linux (Ubuntu/Debian) มี public IP, nginx เป็น reverse proxy / static server |

## 2. พฤติกรรมของ Skill (workflow)

1. **สัมภาษณ์** — skill ถามผู้ใช้ทีละชุด:
   - App: Spring, React หรือทั้งคู่? (สมมติฐาน: แยก repo คนละ pipeline)
   - **Database**: ถามว่าจะ**สร้าง DB ใหม่**รันใน compose บน VM เลยไหม หรือใช้ DB external ที่มีอยู่ (ขอ host/credentials) — ถ้าสร้างใหม่ generate service + volume ให้ พร้อมถามเรื่อง migration (Flyway/Liquibase)
   - **Test stage**: ถามว่าจะรัน unit test ก่อน build ไหม (ถ้าเอา → เพิ่ม stage `test`, fail = หยุด pipeline)
   - **VM bootstrap**: ถามว่าต้องการ `setup-vm.sh` ไหม และเลือกเอาอะไรบ้าง: docker, nginx, certbot, ufw, deploy user, fail2ban — หรือไม่เอาเลย (VM พร้อมแล้ว)
   - **Image retention**: ถามว่าให้เก็บ image เก่าบน VM กี่ version (default 3) → deploy script prune เกินจากนั้น
   - Platform: GitHub, GitLab หรือ mirror ทั้งสอง?
   - Deploy method: SSH / Docker / self-hosted runner?
   - ข้อมูล VM: IP, SSH user, **SSH port กำหนดเองได้** (default 22), domain — ใส่ port ลงทุกคำสั่ง ssh/scp/rsync ใน pipeline (`ssh -p`, `scp -P`)
   - **Deploy path**: กำหนด path บน VM ที่จะวาง `docker-compose.yml` / ไฟล์ deploy ได้ (default `/opt/<app-name>`)
   - **Port expose**: กำหนด port ที่ container expose ออก host ได้เอง (default Spring `8080`, React/nginx `80`) — เขียนลง compose เป็น `host:container` และแนะนำ bind `127.0.0.1:` ถ้าอยู่หลัง nginx
   - Environment: มี staging/prod แยกไหม? branch strategy?
   - **Branch ที่ใช้ deploy**: ถาม branch (เช่น `main`, `release/*`) ต่อ environment
   - **Trigger แบบ manual หรือ auto**: auto = deploy ทันทีเมื่อ push/merge เข้า branch, manual = ต้องกดยืนยัน (GitHub `environment` approval / GitLab `when: manual`)
2. **ตรวจ repo อัตโนมัติ** — สแกนโครงสร้าง project ก่อน generate:
   - ตรวจว่ามี `Dockerfile` / `docker-compose.yml` อยู่แล้วหรือไม่ → **ถ้าไม่มี สร้างให้อัตโนมัติ** โดยดูจากชนิด project (`pom.xml`/`build.gradle` → Spring multi-stage build, `package.json` → React build + nginx stage)
   - ถ้ามีอยู่แล้ว ใช้ของเดิม ไม่เขียนทับ (เสนอปรับปรุงได้ถ้าเห็นปัญหา เช่น ไม่มี multi-stage, ไม่ pin version)
   - ตรวจ Java/Node version จาก config เพื่อเลือก base image ให้ตรง
   - **Spring config ต่อ environment**: ตรวจว่ามี `application-<env>.yml/.properties` ครบตาม environment ที่เลือกไหม → ถ้าไม่มี **ถามผู้ใช้ว่าให้ copy จากไฟล์ไหน** (เช่น จาก `application.yml` หรือ `application-dev.yml`) แล้วสร้างให้พร้อมชี้จุดที่ต้องแก้ (DB URL, credentials — แนะนำใช้ env vars แทน hardcode)
3. **Generate ไฟล์** ตามคำตอบ:
   - `.github/workflows/deploy.yml` หรือ `.gitlab-ci.yml`
   - `deploy/deploy.sh` (pull → build/copy → restart → health check → rollback)
   - `Dockerfile` + `docker-compose.yml` (auto-generate ถ้าไม่มี — ดูข้อ 2)
   - `nginx.conf` (reverse proxy ไป Spring :8080 + เสิร์ฟ React static + SSL certbot)
   - systemd unit สำหรับ Spring JAR (กรณีไม่ใช้ Docker)
3.1 **ไฟล์เพิ่มเติมที่ generate:**
   - `.env.example` — รายการ env vars ที่ต้องมีบน VM (DB URL, credentials, ports) ตัวจริงผู้ใช้สร้างเองบน VM, compose อ่านผ่าน `env_file`
   - **React API URL**: กำหนด URL ของ Spring API ตอน build ต่อ environment ผ่าน build arg (`VITE_API_URL`/`REACT_APP_API_URL`) — ใส่ใน Dockerfile + pipeline
   - `setup-vm.sh` — ตามรายการที่ผู้ใช้เลือกใน bootstrap
4. **Checklist ปิดท้าย** — บอกผู้ใช้ว่าต้องตั้งค่าอะไรเอง: CI secrets, SSH key, `.env` บน VM, firewall, DNS

## 3. โครงสร้าง Skill (ตามแนว skill-creator)

```
deploy-pipeline/
├── SKILL.md              # workflow หลัก + คำถามสัมภาษณ์ + ตรรกะเลือก reference
├── references/           # โหลดเฉพาะไฟล์ที่เกี่ยวกับคำตอบผู้ใช้
│   ├── github-actions.md # โครง workflow, secrets, environments
│   ├── gitlab-ci.md      # โครง .gitlab-ci.yml, CI variables, runner registration
│   ├── mirror-setup.md   # push mirror GitHub↔GitLab + เลือก CI ฝั่งเดียวกันรัน
│   ├── deploy-ssh.md     # ssh-agent ใน CI, rsync/scp, script pattern + rollback
│   ├── deploy-docker.md  # build/push GHCR หรือ GitLab Registry, compose บน VM
│   ├── deploy-runner.md  # ติดตั้ง runner บน VM, ข้อดี (ไม่ต้องเปิด SSH inbound)
│   ├── spring.md         # Maven/Gradle build, JAR + systemd, health endpoint
│   ├── react-nginx.md    # npm build → dist, nginx static + SPA fallback
│   └── security.md       # hardening VM public IP (ดูข้อ 5)
└── assets/               # template ไฟล์สำเร็จรูปมี placeholder ให้แทนค่า
    ├── deploy.sh.template
    ├── nginx-spa-proxy.conf.template
    ├── spring.service.template
    ├── Dockerfile.spring.template       # multi-stage: Maven/Gradle build → JRE runtime
    ├── Dockerfile.react.template        # multi-stage: node build → nginx serve
    └── docker-compose.yml.template
```

หลักการ: SKILL.md สั้น (<500 บรรทัด) ทำหน้าที่ถาม + ชี้ว่าให้อ่าน reference ไหน — Claude อ่านเฉพาะ combination ที่ผู้ใช้เลือก (เช่น GitLab + Docker + Spring ก็อ่านแค่ 3 ไฟล์)

## 4. ตัวอย่าง pipeline ที่ skill จะ generate

**กรณี SSH + script (GitHub Actions):** push → build (Maven/npm) → upload artifact → ssh เข้า VM → รัน deploy.sh → health check → แจ้งผล / rollback อัตโนมัติถ้า fail

**กรณี Docker:** pipeline แยก 2 stage ชัดเจน —
- `build`: build image → push ไป registry ของ platform ตัวเอง (GitHub → **GHCR**, GitLab → **GitLab Container Registry**) tag ด้วย commit SHA + `latest`
- `deploy`: (auto หรือรอ manual approval ตามที่เลือก) ssh เข้า VM → sync `docker-compose.yml` ไปยัง deploy path ที่กำหนด → `docker login` registry → `docker compose pull && up -d` → health check
- VM ต้องมี credential pull image: GHCR ใช้ PAT (read:packages), GitLab ใช้ deploy token
- **Rollback**: compose ใช้ image tag = commit SHA → rollback คือชี้กลับ tag ก่อนหน้าแล้ว `up -d` (deploy script เก็บ SHA ล่าสุดที่ deploy สำเร็จไว้)
- **Concurrency**: กัน deploy ซ้อนด้วย GitHub `concurrency` group / GitLab `resource_group`
- **Image cleanup**: หลัง deploy สำเร็จ prune image เก่าบน VM เก็บไว้ N version ตามที่ผู้ใช้ตอบ
- **SSH host key**: ใส่ host key ของ VM ลง `known_hosts` ใน CI (pin ไว้เป็น secret/variable) — ไม่ใช้ `StrictHostKeyChecking=no`

**กรณี self-hosted runner:** runner บน VM รับ job เอง build+deploy ในเครื่อง ไม่ต้องเปิด SSH จากภายนอก — เหมาะเมื่อกังวลเรื่อง expose port 22

**กรณี mirror GitHub↔GitLab:** เลือก repo หลัก 1 ที่ + ตั้ง push mirror, ให้ CI รันฝั่งเดียว (กันเบิ้ล deploy) อีกฝั่งเป็น backup

## 5. Security (VM public IP — ใส่ใน references/security.md)

- SSH: key-only, ปิด password auth, deploy user แยกสิทธิ์จำกัด, พิจารณาเปลี่ยน port + fail2ban
- Firewall (ufw): เปิดแค่ 22, 80, 443 — Spring :8080 bind localhost ให้ nginx proxy เท่านั้น
- Secrets: เก็บใน GitHub Secrets / GitLab CI Variables (masked+protected) ห้าม hardcode ใน repo
- SSL: certbot + auto-renew
- CI: pin action/image versions, จำกัด branch ที่ deploy ได้ (protected branch)

## 6. แผนการทำงาน (ลำดับถัดไป)

1. ร่าง `SKILL.md` (คำถามสัมภาษณ์ + selection logic)
2. เขียน references ทีละไฟล์ + template ใน assets
3. สร้าง test prompts 2–3 ชุด เช่น "setup pipeline deploy Spring Boot ไป VM 203.0.113.10 ใช้ GitLab" — รันทดสอบด้วย skill-creator eval loop
4. รีวิวผลลัพธ์ → ปรับ skill → รันซ้ำจนพอใจ
5. Optimize description ให้ trigger แม่น แล้ว package เป็น `.skill`

## 7. ข้อที่ต้องตัดสินใจเพิ่ม

- มีหลาย VM / หลาย environment ไหม (ต้องรองรับ inventory)?
- ต้องการ zero-downtime deploy (blue-green) หรือ restart ธรรมดาพอ?
