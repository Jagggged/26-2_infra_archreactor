# ArchReactor 인프라 설계 및 구축 (2026-2학기 최종 과제)

> **한 줄 요약**: 컴퓨터공학부 RISC-V(RV32IM) 웹 시뮬레이터 **ArchReactor**의 실습 시간 동시 접속 폭주에 대응하기 위해 **Solid Cloud** 위에 **Terraform**으로 구축한 이중화 · 사전 gzip Redis 캐시 · HTTPS · 관측성 · DevSecOps 기반 3-Tier 웹 인프라 모노레포

## 0. 공개 저장소 및 제출물 안내
- **과제 통합 모노레포 (공개 저장소)**: https://github.com/Jagggged/26-2_infra_archreactor
- **최종 보고서**: [`docs/REPORT.md`](docs/REPORT.md) · [`docs/REPORT.pdf`](docs/REPORT.pdf)
- **대상 애플리케이션 원본**: 팀 프로젝트 [DKU-ArchReactor](https://github.com/DKU-ArchReactor) (`FE`, `BE`, `CORE`, `TUTOR`)의 소스를 본 과제용으로 통합·이관하여 Solid Cloud 3-Tier 인프라로 재구축함 ([`THIRD_PARTY.md`](THIRD_PARTY.md) 참조)
- **시연 영상**: https://drive.google.com/drive/folders/1ZXHyrfCCj4WnYARYP3_RBEMOQbSgLExV?usp=drive_link (Google Drive 공유 폴더 — Terraform `destroy`→`apply` 재현 및 E2E·부하·장애 대응 시연 영상)

---

## 1. 서비스 우선순위 및 목표 (SLO)
- **1순위 — 성능 · 확장**: App 2대 수평 확장 + Redis 컴파일/사전 gzip 시뮬레이션 캐싱 + Nginx Keepalive/정적 자산 캐시
- **2순위 — 가용성**: Nginx 헬스체크 기반 무중단 페일오버(`max_fails=2`, `fail_timeout=5s`, `proxy_next_upstream`) + `pg_dump` 빠른 백업/복구
- **트레이드오프 요약**: Solid Cloud 쿼터(8 vCPU / 16 GiB)와 Shared Network VRRP 제약 하에 Compute 확장(`app` 2대)과 단일 `lb-fe`·`data-01`(총 `5 vCPU / 10 GiB`) 구성을 선택하고, 빠른 `pg_dump`/`psql` 복구(`RTO < 1s`)로 가용성을 보완함

| 지표 (SLI) | 목표 (SLO) | 실측 결과 | 달성 |
| :--- | :--- | :--- | :---: |
| **API 가용성 (`25 VU, 45s`)** | `>= 99.5%` (Error Budget `0.5%`) | **`99.96%`** (`4 / 9,656` 실패, `429`/`5xx` 0건) | **달성** |
| **응답 지연 (`p95`)** | `<= 3,000ms` (캐시 목표 `<= 500ms`) | **`172.69ms`** (Stage 1 `4.17s` → **24.1배 단축**) | **달성** |
| **피크 처리량 (`RPS`)** | 기준 대비 병목 해소 | **`214.11 req/s`** (Stage 1 `19.17 req/s` → **11.2배 향상**) | **달성** |
| **단일 App 장애 무중단 (S1)** | `>= 99.0%` | **`100.00%`** (`96 / 96` HTTP 200, `max = 75.39ms`) | **달성** |
| **DB 백업·복구 (S4)** | `RTO <= 60s` | **`RTO = 0.836s` · `RPO = 0`** (`pg_dump` `0.525s`) | **달성** |
| **정적/정책/시크릿/CI** | 취약점·노출 `0건` | `Trivy 0` · `Conftest 20/20` · `Gitleaks 0 leaks` · CI `5/5 success` | **달성** |

---

## 2. 인프라 구성 요약 (총 4 VMs · 5 vCPU · 10 GiB RAM)
| 계층 / VM | 스펙 | 주요 역할 |
| :--- | :--- | :--- |
| **Edge / LB / Monitoring** (`archreactor-lb-fe`) | Small (`1 vCPU, 2 GiB`) | Nginx `1.31.10` Self-Signed HTTPS(`:443`, `:80→:443` 리다이렉트 + `/nginx_status` 내부 예외), `FE` 정적 서빙, Prometheus(`:9090`), Grafana(`11.3.0`, `:3000`), Exporters |
| **App Active 1 & 2** (`archreactor-app-01`, `archreactor-app-02`) | Small × 2 (`2 vCPU, 4 GiB`) | `BE` (`:8000`, Gunicorn 2w), `CORE` gRPC (`:50051` 내부망), `TUTOR` gRPC (`:50051` 내부망), `node-exporter` (`:9100`) |
| **Data Tier** (`archreactor-data-01`) | Medium (`2 vCPU, 4 GiB`) | PostgreSQL `16` (`:5432`), Redis `7` (`:6379`), `node-exporter` (`:9100`), `UFW` + `iptables DOCKER-USER` 방화벽 격리 |

---

## 3. 저장소 구조
- [`.github/workflows/ci.yml`](.github/workflows/ci.yml): 모노레포 통합 CI (`infra-sec`, `fe-ci`, `be-ci`, `core-ci`, `tutor-ci`)
- [`terraform/`](terraform/): CloudStack IaC (`main.tf` SSH `01-hardening.conf` 포함, `variables.tf`, `outputs.tf`, `provider.tf`, `terraform.tfvars.example`) 및 `policy/main.rego` (Conftest OPA)
- [`app/`](app/): 통합 애플리케이션 소스 (`FE`, `BE`, `CORE`, `TUTOR`)
- [`config/`](config/): `app/`, `data/`, `lb/nginx.conf.tmpl`, `monitoring/` (`prometheus.yml.tmpl`, `docker-compose.yml.tmpl`, `grafana/`)
- [`scripts/`](scripts/): `render-configs.sh` (동적 IP 렌더링), `deploy.sh` (원클릭 배포), `harden-data-fw.sh`, `backup-db.sh`
- [`tests/k6-load.js`](tests/k6-load.js): 25 VU 45초 부하 테스트 스크립트 (HTTPS 지원)
- [`scenarios/`](scenarios/): 장애·보안 포스트모템 ([`S1-app-failover.md`](scenarios/S1-app-failover.md), [`S4-data-security-and-recovery.md`](scenarios/S4-data-security-and-recovery.md))
- [`evidence/`](evidence/): `conftest`, `trivy`, `s4-secret-drill`(`gitleaks`), `terraform`, `k6` 3단계, `s1`, `s4`, CI·모니터링·웹 실측 증빙
- [`docs/`](docs/): [`REPORT.md`](docs/REPORT.md), [`REPORT.pdf`](docs/REPORT.pdf)
- [`ai-log.md`](ai-log.md) · [`THIRD_PARTY.md`](THIRD_PARTY.md)

---

## 4. 재현 및 실행 방법
```bash
# 0. OpenVPN 연결 후 예시 파일 복사 및 실제 시크릿 입력 (Git 커밋 제외)
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
cp config/data/.env.example config/data/.env
cp config/app/.env.example config/app/.env
cp config/monitoring/.env.example config/monitoring/.env

# 1. 정책 · 정적 분석 · 시크릿 검사 & Terraform 배포 (`destroy -> apply` 재현 가능)
terraform -chdir=terraform fmt -check
terraform -chdir=terraform init
terraform -chdir=terraform validate
conftest test --parser hcl2 -p terraform/policy terraform/*.tf
trivy config terraform
gitleaks git . --no-banner
terraform -chdir=terraform apply

# 2. 동적 IP 렌더링 및 전체 계층 원클릭 배포 (Data + 방화벽 + App + HTTPS LB + Monitoring)
./scripts/deploy.sh

# 3. 부하 테스트 & 백업 (LB_IP / DATA_IP 자동 조회)
BASE_URL="https://$(terraform -chdir=terraform output -raw lb_fe_ip)" k6 run tests/k6-load.js
./scripts/backup-db.sh
```
