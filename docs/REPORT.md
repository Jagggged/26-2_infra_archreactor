# 인프라 설계 및 구축 최종 과제 보고서: ArchReactor

> **과목**: 인프라 설계 및 구축 (2026학년도 2학기)  
> **작성자**: 단국대학교 컴퓨터공학과 `32213415 이재균` (개인 과제)  
> **공개 저장소**: https://github.com/Jagggged/26-2_infra_archreactor  
> **시연 영상**: https://drive.google.com/drive/folders/1ZXHyrfCCj4WnYARYP3_RBEMOQbSgLExV?usp=drive_link  
> **대상 서비스**: **ArchReactor** — 교육용 RISC-V(RV32IM) 웹 컴파일·5단계 파이프라인 시뮬레이터 & AI 튜터 플랫폼 ([원본 팀 프로젝트 DKU-ArchReactor](https://github.com/DKU-ArchReactor) 이관·인프라 재구축)

---

## 1. 서론

### 1.1. 과제 요약

| 항목 | 상세 내용 |
| :--- | :--- |
| **서비스명** | **ArchReactor** (컴퓨터공학부 RISC-V 아키텍처 웹 실습·시뮬레이션 플랫폼) |
| **타깃 사용자** | **학부생** (설치 없는 실습), **교수·강사진** (강의/예제 시연), **개발자** (파이프라인 병목 프로파일링) |
| **핵심 문제** | ① 기존 로컬 시뮬레이터(Venus, RARS)의 설치·크로스 컴파일 진입 장벽<br>② 학부 실습 분반 동시 접속 시 GCC 컴파일 + gRPC 파이프라인 시뮬레이션 CPU 병목 및 `429` 실패 |
| **우선순위** | **1순위: 성능·확장** (App 수평 확장 + 2단 Redis 캐싱) / **2순위: 가용성** (무중단 페일오버 + 고속 백업·복구) |
| **핵심 목표 (SLO)** | 가용성 `>= 99.5%`, `25 VU` 피크 `p(95) <= 500ms` (상한 `3,000ms`), S1 장애 시 `>= 99%`, DB `RTO <= 60s` |
| **인프라 규모** | **Solid Cloud 4개 VM (`5 vCPU`, `10 GiB RAM`)** — `lb-fe` (1/2) · `app-01,02` (각 1/2) · `data-01` (2/4) |
| **핵심 기술 스택** | Terraform `1.10.5`, Nginx `1.31.10` (HTTPS), FastAPI, gRPC, PostgreSQL `16`, Redis `7`, Prometheus/Grafana, Conftest/Trivy/Gitleaks, GitHub Actions CI |
| **최종 달성 수치** | **`214.11 req/s`** (11.2배↑), **`p(95) = 172.69ms`** (24.1배↓), 가용성 **`99.96%`**, S1 **`100.00%`**, DB **`RTO 0.836s` · `RPO=0`** |
| **시연 영상** | https://drive.google.com/drive/folders/1ZXHyrfCCj4WnYARYP3_RBEMOQbSgLExV?usp=drive_link (Google Drive 공유 폴더) |

### 1.2. 추진 배경 및 대상 서비스 개요

컴퓨터 구조 및 시스템 프로그래밍 교육에서는 5단계 파이프라인(`IF-ID-EX-MEM-WB`), 데이터 포워딩, Load-Use 스톨, 분기 플러시 동작을 직관적으로 이해하는 것이 핵심이다. 원본 팀 프로젝트 **ArchReactor**([DKU-ArchReactor](https://github.com/DKU-ArchReactor))는 브라우저에서 C/RV32IM 코드를 작성하면 백엔드 격리 환경에서 RISC-V ELF 바이너리를 빌드(`BE`)하고, gRPC 시뮬레이션 엔진(`CORE`)으로 사이클별 래치·레지스터·메모리 스냅샷을 생성하며, DWARF 심볼·트레이스 기반 AI 튜터(`TUTOR`) 해설을 제공하는 4-모듈 웹 플랫폼이다.

그러나 기존 단일 서버 또는 미최적화 배포 구조에서는 실습 시간대에 다수 학생이 동시에 **컴파일**과 **시뮬레이션 실행**을 누를 경우 CPU 포화와 gRPC 동시성 제한(`RESOURCE_EXHAUSTED` → HTTP `429`)이 발생하며, 서버 1대 장애 시 실습 전체가 중단되는 한계가 있었다. 본 과제에서는 이를 **Terraform 기반 코드형 인프라(IaC)**, **2-Node Active-Active 앱 계층 + 사전 gzip Redis 캐시**, **HTTPS/방화벽/정책 자동화(DevSecOps)**, **관측성 스택**으로 재설계하여 정량 검증하였다.

---

## 2. 본론

### 2.1. 기획·요구사항 및 규모 산정

#### (1) 우선순위 선정과 트레이드오프

네 가지 설계 축(성능·확장, 가용성, 보안·규제, 비용 효율) 중 도메인 특성에 따라 아래 우선순위를 선택했다.

| 순위 | 축 | 선택 이유 | 얻은 것 | 양보한 것 (트레이드오프) |
| :---: | :--- | :--- | :--- | :--- |
| **1순위** | **성능·확장** | 실습 분반 동시 컴파일·시뮬레이션 폭주 대응 및 응답속도 체감 직결 | App 2대 수평 확장, 2단 Redis 캐싱(`compile` + `pre-gzip sim`) | 8 vCPU 쿼터 제약 하에 LB/DB 이중화 대신 App 노드 확장에 vCPU 집중 배분 |
| **2순위** | **가용성** | 수업 중 서버 일부 중단 시 실습 마비 방지 | Nginx 자동 페일오버(`max_fails=2`, `fail_timeout=5s`), 고속 `pg_dump` 복구 | Shared Network L2 VRRP 제약으로 단일 `lb-fe` 유지, DB 비동기 복제 대신 `RTO < 1s` 덤프 복구 |
| (균형) | **보안·비용** | 교내 실습 환경·임시 계정 기반, 쿼터 효율 필수 | SSH 키 전용, `UFW + DOCKER-USER`, Self-Signed TLS, DevSecOps 0건 | WAF/외부 KMS/상용 인증서 대신 로컬·CI 게이트 및 사설 TLS로 과설계 배제 |

#### (2) 트래픽·규모 산정 근거

* **사용자 규모 가정**: 단국대 컴퓨터공학과 전공 실습 1개 분반(`40~50명`) + 복습·타 분반 접속을 합산해 **동시 접속 `50~80명`** 수준으로 가정.
* **피크 부하 (`25 VU`) 산정**: 실습 중 에디터 편집/탐색 시간 대비 `[컴파일+시뮬레이션]` 버튼 동시 요청 비율을 약 `30~40%`로 추정해 **최대 `25 VU` (45초 연속 부하, think-time `0.2s`)** 를 피크 부하 시나리오로 정의.
* **데이터·트래픽 크기 산정**: `tests/k6-load.js` 기준 `POST /api/v1/simulation/run` 200사이클 트레이스 1건의 비압축 JSON 크기는 약 `527 KB`(`527,674 B`), 사전 gzip 압축 시 약 `45 KB`(`45,067 B`)로 확인되어, 사전 압축 캐싱 시 응답 크기와 직렬화·압축 CPU를 **약 91.5% 절감**할 수 있다.

#### (3) SLI · SLO 및 Error Budget 정의

| 서비스 수준 지표 (SLI) | 목표치 (SLO) | 비고 / Error Budget |
| :--- | :--- | :--- |
| **API 요청 성공률 (가용성)** | **`>= 99.5%`** | 30일(`43,200분`) 기준 **Error Budget `0.5%` (약 `216분` 허용)** |
| **전체 요청 응답 지연 (`p95`)** | `<= 3,000ms` (**최적화 목표 `<= 500ms`**) | `k6` 임계값 `p(95) < 3,000ms`, 캐시 적용 후 `500ms` 미만 목표 |
| **단일 App 장애 시 가용성 (S1)** | **`>= 99.0%`** | `250ms` 연속 호출 중 `app-01` 강제 종료 시 무중단 전환 |
| **데이터베이스 복구 목표 (S4)** | **`RTO <= 60s` / `RPO = 0` (스냅샷 기준)** | `scripts/backup-db.sh` (`pg_dump --clean`) 및 `psql` 복원 |

* **Error Budget 산정 및 달성 여유율**: 월 30일(`43,200분`) 기준 가용성 `99.5%`의 허용 중단 예산(Error Budget)은 `43,200분 × 0.5% = 216분(3.6시간)`이다. Stage 3 실측 가용성 **`99.96%`** (실패율 `0.04%`) 기준 월 환산 오차 소비량은 약 `17.3분` 수준으로, 허용 예산의 **`8.0%`만 소진(`92.0%` 여유)** 하고 목표를 충족했다.

---

### 2.2. 전체 아키텍처 및 워크플로우 설계

#### (1) 시스템 전체 아키텍처 구성도

```mermaid
flowchart LR
    subgraph Client["OpenVPN Client Network"]
        U["Browser / k6 Client"]
    end

    subgraph Edge["archreactor-lb-fe (1 vCPU, 2 GiB)"]
        NGX["Nginx 1.31.10\n:443 Self-Signed TLS\n:80 -> :443 Redirect\n(/nginx_status internal only)"]
        FE["FE Static Bundle (React 19)\n/assets 7d immutable cache"]
        MON["Prometheus :9090 (5s)\nGrafana 11.3.0 :3000\nnginx-exporter :9113\nnode-exporter :9100"]
    end

    subgraph App1["archreactor-app-01 (1 vCPU, 2 GiB)"]
        BE1["BE FastAPI/Gunicorn :8000"]
        CORE1["CORE gRPC :50051 (internal)"]
        TUTOR1["TUTOR gRPC :50051 (internal)"]
        NE1["node-exporter :9100"]
    end

    subgraph App2["archreactor-app-02 (1 vCPU, 2 GiB)"]
        BE2["BE FastAPI/Gunicorn :8000"]
        CORE2["CORE gRPC :50051 (internal)"]
        TUTOR2["TUTOR gRPC :50051 (internal)"]
        NE2["node-exporter :9100"]
    end

    subgraph Data["archreactor-data-01 (2 vCPU, 4 GiB | UFW + DOCKER-USER)"]
        PG["PostgreSQL 16 :5432\n(app-01, app-02 allowlist)"]
        RD["Redis 7 AOF :6379\ncompile & pre-gzip sim cache"]
        NE3["node-exporter :9100\n(lb-fe allowlist)"]
    end

    U -->|"HTTPS :443 / Grafana :3000"| NGX
    NGX --> FE
    NGX -->|"HTTP Keepalive (32)\nRound-Robin + next_upstream"| BE1
    NGX -->|"HTTP Keepalive (32)\nRound-Robin + next_upstream"| BE2
    BE1 <--> CORE1
    BE1 <--> TUTOR1
    BE2 <--> CORE2
    BE2 <--> TUTOR2
    BE1 & BE2 -->|"TCP :5432 / :6379"| PG & RD
    MON -.->|"Scrape :9100 /nginx_status"| NE1 & NE2 & NE3 & NGX
```

* **구현과 도식의 1:1 일치 검증**:
  * `terraform/main.tf`는 위 정확히 4개 VM(`lb_fe`, `app[0]`, `app[1]`, `data`)을 생성한다.
  * `config/app/docker-compose.yml`은 `core`·`tutor`의 호스트 `ports:` 노출을 제거해 `be`와 같은 Docker 네트워크 내부에서만 `:50051`로 통신하며, `be`만 `:8000`으로 `lb-fe` Nginx와 통신한다.
  * `node-exporter`는 Edge/App/Data 4개 VM 모두 Compose에 통합되어 `network_mode: host` `:9100`으로 메트릭을 노출하며, `data-01`의 `:9100`은 UFW로 `lb-fe` 출발지만 허용한다.

#### (2) 핵심 워크플로우 도식 (요청 처리 · 배포 자동화 · 장애/보안 대응)

```mermaid
sequenceDiagram
    autonumber
    participant C as Client (HTTPS)
    participant LB as Nginx LB (:443)
    participant BE as App BE (:8000)
    participant RD as Redis 7 (:6379)
    participant CR as CORE gRPC (:50051)

    C->>LB: POST /api/v1/build/compile (C source)
    LB->>BE: Round-Robin proxy (keepalive 32)
    BE->>RD: GET cache:compile:<sha256>
    alt Compile Cache Hit
        RD-->>BE: Cached ASM, ELF artifact_id & token
    else Compile Cache Miss
        BE->>BE: riscv64-gcc cross-compile + ELF build
        BE->>RD: SET artifact & cache:compile (TTL 600s)
    end
    BE-->>C: HTTP 201 (simulation_token)

    C->>LB: POST /api/v1/simulation/run (Accept-Encoding: gzip)
    LB->>BE: Round-Robin proxy (app-01 / app-02 무상태 공유)
    BE->>RD: GET cache:sim:gz:<elf_sha256>:<mode>:<cycles>
    alt Pre-gzip Sim Cache Hit
        RD-->>BE: Compressed JSON bytes (~45 KB)
        BE-->>C: HTTP 200 Content-Encoding: gzip (재압축 CPU 0)
    else Sim Cache Miss
        BE->>CR: Simulate gRPC (:50051)
        CR-->>BE: Cycle snapshots (~527 KB JSON)
        BE->>RD: SET gzip(level=4) bytes (TTL 600s)
        BE-->>C: HTTP 200
    end
```

```mermaid
flowchart LR
    subgraph Workflow_Deploy["배포 워크플로우 (Git Push -> Solid Cloud)"]
        G1["Git Push main"] --> CI["GitHub Actions 5 Jobs\ninfra-sec / fe / be / core / tutor"]
        V1["VPN PC: terraform apply\n(1m07s, 01-hardening.conf)"] --> V2["scripts/render-configs.sh\nterraform output -> .tmpl 렌더링"]
        V2 --> V3["scripts/deploy.sh\nknown_hosts 정리 -> Data+FW -> App -> LB+Monitoring"]
    end
```

```mermaid
flowchart TB
    subgraph Workflow_Incident["시나리오 대응 워크플로우 (S1 & S4)"]
        S1A["S1: app-01 be 중단 감지\n(max_fails=2, Connection refused)"] --> S1B["proxy_next_upstream 즉시 app-02 우회\n(요청 손실 0건, 100.00%)"]
        S1B --> S1C["app-01 복구 후 fail_timeout=5s 뒤 자동 재진입"]
        S4A["S4: 비인가 포트/시크릿/삭제 사고"] --> S4B["UFW+DOCKER-USER DROP / Gitleaks 차단 / backup-db.sh -> psql RTO 0.836s"]
    end
```

#### (3) SPOF 제거 및 부하 분산·캐시 상세 설계

* **무상태(Stateless) App 2중화**: 인증 JWT(공유 `JWT_SECRET_KEY`), 사용자 파일(`PostgreSQL`), 익명 컴파일 아티팩트/컴파일 캐시/시뮬레이션 캐시(`Redis`)를 전부 `data-01`로 외부화하여 `app-01`과 `app-02`가 완전히 동등하게 요청을 처리할 수 있다.
* **Nginx Keepalive 및 사전 gzip 캐시 (`compile_cache.py`)**:
  * `config/lb/nginx.conf.tmpl`에서 업스트림 `keepalive 32`로 매 요청 TCP 3-way handshake를 제거했고, `/assets/` 정적 JS/CSS는 `expires 7d` + `Cache-Control "public, immutable"`을 적용했다.
  * `BE`의 `compile_cache.py`는 동일 소스 컴파일을 건너뛰는 **`cache:compile:<sha256>`** (TTL 600s)과 시뮬레이션 결과를 `gzip.compress(..., compresslevel=4)`로 미리 압축해 저장하는 **`cache:sim:gz:<sha256>:<mode>:<cycles>`** 로 `25 VU` 동시 요청 시 재연산 및 매 요청 재압축 CPU 부하를 제거한다.
* **잔여 단일점(`lb-fe`, `data-01`) 완화 근거**: 8 vCPU 한도 내에서 `lb-fe`의 Nginx·Prometheus·Grafana·Node Exporter 및 `data-01`의 PostgreSQL·Redis·Node Exporter는 `restart: unless-stopped`와 Redis AOF(`--appendonly yes`), `pg_dump` 빠른 복구(`0.836s`)로 복원력을 확보했다.

---

### 2.3. Terraform 구축·재현성 및 DevSecOps 보안

#### (1) Terraform IaC 구성 및 `destroy → apply` 재현 검증

`terraform/` 디렉토리는 `provider.tf`, `variables.tf`, `outputs.tf`, `main.tf`, `terraform.tfvars.example`, `policy/main.rego`로 역할을 분리하고 민감 변수(`api_key`, `secret_key`)에 `sensitive = true`와 기본값 금지 정책을 적용했다.

| 리소스 / 데이터 소스 | 사양 (`Small`/`Medium`) | 개수 | 주요 설정 및 역할 |
| :--- | :--- | :---: | :--- |
| `cloudstack_instance.lb_fe` | `Small` (`1 vCPU, 2 GiB`) | 1 | Edge Nginx HTTPS LB, FE 정적 서빙, Prometheus/Grafana, `expunge = true` |
| `cloudstack_instance.app` | `Small` (`1 vCPU, 2 GiB`) | 2 | `archreactor-app-01/02` (`BE` + `CORE` + `TUTOR` + `node-exporter`), `expunge = true` |
| `cloudstack_instance.data` | `Medium` (`2 vCPU, 4 GiB`) | 1 | `archreactor-data-01` (`PostgreSQL 16` + `Redis 7` + `node-exporter`), `expunge = true` |
| `locals.docker_init` (`cloud-init`) | `Ubuntu_24.04` 공통 | 4 VM | `ssh_authorized_keys` 주입, `01-hardening.conf` 적용, Docker 공식 설치 및 활성화 |

* **동적 IP 자동화 (`render-configs.sh` + `deploy.sh`)**: Solid Cloud DHCP가 VM 재생성 시 매번 새로운 `10.0.10.x` IP를 할당하더라도, `deploy.sh`가 `terraform output -json`을 읽어 ① `ssh-keygen -R`로 IP 풀 재사용 호스트 키 충돌을 해소하고, ② `nginx.conf`·`prometheus.yml`·`monitoring/docker-compose.yml`·App `.env`를 동적 렌더링하며, ③ Self-Signed TLS 인증서 SAN(`subjectAltName=IP:<LB_IP>`)을 자동 발급·갱신한다.
* **실측 재현 시간 (`evidence/terraform-verify.txt`)**:
  * `terraform fmt -check`: 통과 (`fmt OK`) / `terraform validate`: 통과 (`Success!`)
  * 4개 인스턴스 완전 삭제(`terraform destroy`): **`2m31s`** (`expunge = true`로 쿼터 즉시 반환)
  * 4개 인스턴스 재생성(`terraform apply`): **`1m07s`** (`cloud-init` SSH 하드닝 및 Docker 설치 완료 후 `deploy.sh` 원클릭 배포 정상 완료)

#### (2) 보안 통제 및 다층 방어

1. **SSH 접근 통제 (`01-hardening.conf`)**: Ubuntu `sshd`의 `first-match-wins` 규약을 반영해 `/etc/ssh/sshd_config.d/01-hardening.conf`를 `50-cloud-init.conf`보다 우선 배치했다. `sshd -T` 실측 결과 `permitrootlogin no`, `pubkeyauthentication yes`, `passwordauthentication no`, `kbdinteractiveauthentication no` 적용 및 비밀번호 인증 시도 시 `Permission denied (publickey)` 차단을 검증했다.
2. **전송 구간 암호화 (Self-Signed HTTPS)**: 외부 HTTP(`:80`) 요청은 `301 https://$host$request_uri`로 강제 리다이렉트하고 TLS `1.2/1.3` 기반 `:443` 종단을 적용했다. 단, 내부 `nginx-exporter` 스크래핑용 `location = /nginx_status`만 `:80` 블록에 내부 IP/Docker 브리지 `allow` + `deny all` 예외를 두어 모니터링 무중단성과 외부 차단(`403 Forbidden`)을 양립했다.

```nginx
# config/lb/nginx.conf.tmpl (업스트림 페일오버 및 :80 내부 메트릭 예외 발췌)
upstream archreactor_backend {
    server __APP01_IP__:8000 max_fails=2 fail_timeout=5s;
    server __APP02_IP__:8000 max_fails=2 fail_timeout=5s;
    keepalive 32;
}
server {
    listen 80;
    location = /nginx_status { stub_status on; allow 127.0.0.1; allow 172.16.0.0/12; allow __LB_IP__; deny all; }
    location / { return 301 https://$host$request_uri; }
}
```

3. **데이터 계층 이중 방화벽 (`scripts/harden-data-fw.sh`)**: Docker 포트 매핑이 호스트 `INPUT` 체인을 우회하는 문제를 차단하기 위해 `UFW`(`22/tcp`, `app-01/02`→`5432,6379`, `lb-fe`→`9100`만 허용)와 **`iptables DOCKER-USER` 체인** + `systemd` 유닛(`archreactor-docker-fw.service`)을 함께 적용했다.

```bash
# scripts/harden-data-fw.sh (UFW + DOCKER-USER 커널 화이트리스트 핵심 발췌)
sudo ufw default deny incoming
sudo ufw allow from "$APP01" to any port 5432 proto tcp && sudo ufw allow from "$APP02" to any port 5432 proto tcp
sudo ufw allow from "$APP01" to any port 6379 proto tcp && sudo ufw allow from "$APP02" to any port 6379 proto tcp
sudo ufw allow from "$LB_IP" to any port 9100 proto tcp
iptables -A DOCKER-USER -i "$EXT_IF" -s "$APP01" -p tcp -m multiport --dports 5432,6379 -j RETURN
iptables -A DOCKER-USER -i "$EXT_IF" -s "$APP02" -p tcp -m multiport --dports 5432,6379 -j RETURN
iptables -A DOCKER-USER -i "$EXT_IF" -p tcp -m multiport --dports 5432,6379 -j DROP
```

4. **시크릿·라이선스 관리**: `*.tfvars`, `*.tfstate*`, `.env`, `*.key` 및 렌더링 파일을 `.gitignore`에 등재했고, `gitleaks git/dir` 상시 스캔 및 [`THIRD_PARTY.md`](../THIRD_PARTY.md) 내 `nginx/1.31.10`, `Grafana 11.3.0(AGPL)`, `k6 v2.4.0(AGPL)`, `Redis 7(RSALv2/SSPLv1)` 등 버전·라이선스 조건을 정리했다.

#### (3) 정적 분석 · Policy as Code · 모노레포 통합 CI

| 검증 도구 | 검사 대상 | 실측 결과 | 증빙 |
| :--- | :--- | :--- | :--- |
| **Trivy (`0.76.2`)** | `terraform/`, 배포용 Dockerfile 3종 + 개발용 `BE/CORE Dockerfile` | **루트 전체(`trivy config .`) 포함 `0` Misconfigurations** (`USER non-root`, `HEALTHCHECK` 조치) | [`trivy-after.txt`](../evidence/trivy-after.txt) |
| **Conftest (`0.71.1` / OPA)** | `terraform/policy/main.rego` (4종 정책: `expunge`, `user_data`, 사양 상한, 시크릿 변수) | 정상 코드 **`20/20 passed`** · 의도적 위반 `bad.tf` **`5/5 failures` 차단 검증** | [`conftest-pass.txt`](../evidence/conftest-pass.txt), [`conftest-violation-test.txt`](../evidence/conftest-violation-test.txt) |
| **Gitleaks (`8.30.1`)** | Git 커밋 전체 + `evidence/` + 추적 파일 | **`0 leaks`** (로컬 전용 `.env`/`tfvars` 외 유출 0건) | [`s4-secret-drill.txt`](../evidence/s4-secret-drill.txt) |
| **GitHub Actions CI** | `.github/workflows/ci.yml` 5 Jobs (`infra-sec`, `fe-ci`, `be-ci`, `core-ci`, `tutor-ci`) | Push 시 자동 정적·정책·시크릿·유닛·컨트랙트·도커 스모크 테스트 **5/5 `success`** | [`ci-runs.txt`](../evidence/ci-runs.txt) |

* **정적 분석 및 Policy as Code 상세 조치 내역**:
  * **Conftest OPA (`terraform/policy/main.rego`) 4대 규칙**: ① 모든 `cloudstack_instance` `expunge = true` 강제(삭제 시 쿼터 즉시 반환), ② 모든 인스턴스 `user_data` SSH 하드닝 부트스트랩 강제, ③ `small_offering`/`medium_offering` 기본값 `Small`/`Medium` 상한 통제(비용 가드레일), ④ `api_key`/`secret_key` `sensitive = true` 및 하드코딩 기본값 금지. GitHub Actions Runner는 OpenVPN 사설망 접근이 불가해 CI에서는 `--parser hcl2` 정적 HCL 검사를 자동 실행하고, 로컬 VPN 환경에서 `terraform validate` 및 의도적 위반 `bad.tf` 5건(`5 tests, 0 passed, 5 failures`) 차단을 교차 검증했다.

```rego
# terraform/policy/main.rego (Policy as Code 가드레일 발췌)
allowed_offerings := {"Small", "Medium"}
sensitive_vars := {"api_key", "secret_key"}
deny contains msg if {
    some name, configs in object.get(object.get(input, "resource", {}), "cloudstack_instance", {})
    some cfg in configs
    not cfg.expunge == true
    msg := sprintf("cloudstack_instance.%s must set expunge = true", [name])
}
```
  * **Trivy Config (`v0.76.2`) 조치**: 신규 작성한 `terraform/`과 배포용 `BE/Dockerfile.prod`(`appuser`), `CORE/Dockerfile.server`, `TUTOR/Dockerfile`은 초기·최종 스캔 모두 `0 Misconfigurations`를 기록했다. 추가로 교차 검증 과정에서 개발·로컬 테스트용 `app/BE/Dockerfile`, `app/CORE/Dockerfile`에 `USER`/`HEALTHCHECK` 누락 4건(`DS-0002`, `DS-0026`)이 확인되어 동일하게 non-root `USER`와 `HEALTHCHECK`를 보완, 저장소 루트 전체 `trivy config .` 기준 `0 Misconfigurations`를 달성했다. (`nginx:alpine`은 배포 시 `nginx:1.31.10-alpine` 태그로 버전 고정.)

![GitHub Actions 5-Job Monorepo CI 통과 화면](../evidence/screenshot-ci.png)

---

### 2.4. 정량 검증: E2E · 3단계 부하 테스트 · 관측성 · 백업/복구

#### (1) E2E 기능 및 HTTPS 동작 검증 (`evidence/e2e-verify.txt`)

재생성 직후 HTTPS 엔드포인트(`https://<LB_IP>`)를 통해 전체 사용자 흐름을 검증했다.
* **인증·CRUD**: 회원가입(`201`) → 로그인(`200`) → 내 정보(`200`) → 파일 생성(`201`) / 삭제(`204`) 정상.
* **캐시 & gRPC & Round-Robin**: 컴파일 캐시 `miss 1091.1ms → hit 49.5ms`, 시뮬레이션+Tutor 사전 gzip 캐시 `miss 961.2ms (raw 63,697 B) → hit 64.6ms (gzip 45,067 B / 원문 527,674 B)`, 공유 Redis ELF 조회(`6,032 B`), 6회 연속 헬스 프로브 분산(`app-01 +3`, `app-02 +4`).

![ArchReactor HTTPS Simulator 화면](../evidence/screenshot-app-simulator.png)

#### (2) `k6` 3단계 부하 테스트 및 병목 이동 분석 (`25 VU`, `45s`, HTTPS)

동일 스크립트(`tests/k6-load.js`: `FE GET`, `Health GET`, `Compile POST`, `Simulation POST`)로 단계별 요소를 분리 측정해 병목 지점과 해결 효과를 정량 비교했다.

| 측정 단계 | 인프라·캐시 조건 | 처리량 (`http_reqs`) | `iterations` | 지연 `avg` | 지연 `p(95)` | 실패율 (`http_req_failed`) | CPU (`app-01` / `app-02`) |
| :--- | :--- |---:|---:|---:|---:|---:| :--- |
| **Stage 1** (`k6-before`) | App **1대** (`app-02` 중지), 캐시 **OFF** | `19.17 req/s` (`892`건) | `223` (`4.79/s`) | `1.04s` | **`4.17s`** | **`20.96%`** (`187`건 **HTTP `429`**) | `81.84%` / `0.75%` |
| **Stage 2** (`compile-cache`) | App **2대** + **컴파일 캐시 ON** / 시뮬 캐시 OFF | `182.91 req/s` (`8,416`건) | `2,104` (`45.73/s`) | `63.46ms` | `165.56ms` | **`23.62%`** (`1,985`건 **HTTP `429`** + `401` 3건) | `81.29%` / `84.40%` |
| **Stage 3** (`k6-after`) | App **2대** + **컴파일 & 사전 gzip 시뮬 캐시 ON** + Keepalive + HTTPS | **`214.11 req/s`** (`9,656`건) | **`2,414`** (`53.53/s`) | **`47.51ms`** | **`172.69ms`** | **`0.04%`** (`4`건 `401`, **`429`/`5xx` 0건**) | **`26.27%` / `24.78%`** |

* **병목 이동(Bottleneck Shifting) 진단**:
  1. **Stage 1 (컴파일+시뮬레이션 CPU 포화)**: 단일 App VM(`1 vCPU`)에서 매 요청 GCC 실행과 시뮬레이션이 겹쳐 `app-01` CPU가 `81.84%`까지 포화되고, `CORE` gRPC 동시성 한도 초과(`HTTP 429` 187건, `p95=4.17s`)로 SLO를 미달했다.
  2. **Stage 2 (컴파일 가속 후 `core` 시뮬레이션으로 병목 이동)**: `app-02` 복구 및 Redis 컴파일 캐시 활성화로 컴파일 응답이 가속되자 전체 처리량이 **약 9.5배(`19.17 → 182.91 req/s`)** 급증했으나, 반작용으로 10배 늘어난 동시 시뮬레이션 요청이 `CORE:50051`로 쏟아져 **`Sim 200` 성공률 5%(`429` 1,985건)** 로 병목이 후단에 집중되었다.
  3. **Stage 3 (사전 gzip 시뮬레이션 캐시로 최종 해소)**: `cache:sim:gz:*` 사전 압축 캐시가 동작하면서 `Redis` `keyspace_hits=16,184` (`misses=8`)를 기록했고, `CORE` gRPC·gzip 재압축 CPU 부하가 해소되어 App CPU가 **`24.78~26.27%`** 로 내려갔다. 결과적으로 Stage 1 대비 처리량 **11.2배 상승**, `p95` 지연 **24.1배 단축(`4.17s → 172.69ms`)**, **가용성 `99.96%`** 로 모든 SLO를 달성했다.
  4. *(실측 예외 관찰)* Stage 3 실패 4건(`0.04%`)은 `429`/`5xx`가 아니라 `app-01` 로그의 `POST /api/v1/simulation/run` `HTTP 401`로, `app-02`가 `int(time.time())` `iat`로 발급한 토큰을 Round-Robin으로 수 ms 뒤 받은 `app-01`이 sub-second 시각 경계에서 `PyJWT` 검증 시 거부한 현상임을 서버 타임스탬프·로그로 규명했다.

#### (3) 관측성 (Prometheus `6/6 up` & Grafana `11.3.0`)

`lb-fe`의 Prometheus(`v2.55.1`)가 `nginx-exporter:9113`, 4대 노드 `node-exporter:9100`, `localhost:9090` 총 6개 타깃을 5초 주기로 수집(`6/6 up`)하며, Grafana 대시보드에서 Stage 1→2→3 부하 스파이크 및 노드별 CPU/메모리/RPS 추이를 실시간 관측했다.

![Grafana Infrastructure Overview 대시보드](../evidence/screenshot-grafana.png)

#### (4) 백업·복구 및 RPO·RTO 측정 (`evidence/db-backup-restore.txt`)

`scripts/backup-db.sh`로 `backup_sentinel` 더미 행이 포함된 PostgreSQL `16`을 `pg_dump --clean --if-exists`로 백업(**`0.525s`**, `13,421 B`)한 뒤 `DELETE`로 손실을 재현하고 `psql` 복원을 수행해 **`RTO = 0.836s`**, 백업 스냅샷 기준 **`RPO = 0`** (`sentinel_count=1` 100% 복원)을 측정했다. 생성된 `.sql` 파일(`evidence/archreactor_pg_20261209_184545.sql`)은 테스트 더미 계정만 포함되어 개인정보 노출 없음을 검수했다.

---

### 2.5. 장애·보안 시나리오 대응 요약

| 시나리오 | 재현 상황 | 대응 목표 | 실측 결과 및 핵심 개선 | 상세 포스트모템 |
| :--- | :--- | :--- | :--- | :--- |
| **S1 (장애)** | `250ms` 연속 호출 중 `app-01` `be` 강제 종료(`kill`) 후 복구(`start`) | 가용성 `>= 99%`, 무중단 전환 | **`96 / 96` (`100.00%` 성공)**, `p50=42.34ms` / `max=75.39ms`. Nginx `proxy_next_upstream` 즉시 우회 및 `fail_timeout=5s` 자동 복귀 | [`S1-app-failover.md`](../scenarios/S1-app-failover.md) |
| **S4 (보안·복구)** | ① 외부 VPN 클라이언트의 `data-01` 접근<br>② `/tmp` 더미 시크릿 유출 훈련<br>③ DB 행 삭제 유실 재현 | 비인가 접근 `0%`, `0 leaks`, `RTO <= 60s` | ① `nc` `5432/6379/9100` 전부 차단 (`DOCKER-USER DROP 22 pkts`)<br>② 더미 PAT `gitleaks` 탐지(`exit=1`)→삭제→`0 leaks`<br>③ `pg_dump` `0.525s` / 복원 **`RTO=0.836s` · `RPO=0`** | [`S4-data-security-and-recovery.md`](../scenarios/S4-data-security-and-recovery.md) |

#### (1) S1 App 노드 장애 페일오버 타임라인 및 전후 비교 (`evidence/s1-failover.txt`)

| 경과 (`t`) | 시각 (`KST`) | 관측 지표 / Nginx 로그 / 조치 내용 |
| :--- | :--- | :--- |
| `0.00s` | `18:39:35.155` | `250ms` 간격 `GET https://<LB_IP>/api/v1/health` 연속 프로브 시작 (`36~54ms` 안정 응답) |
| `5.01s` | `18:39:40.113` | `app-01` `docker compose kill be` 실행 지시 (`6.24s` 강제 종료 완료) |
| `6.00s` | `18:39:41.173` | Nginx `104: Connection reset` / `111: Connection refused` 감지(`max_fails=2`) → `app-02` 즉시 우회(**HTTP `200`**, `61.15ms`) |
| `11.51s` | `18:39:46.689` | `fail_timeout=5s` 만료 재탐색 후 `app-02` 자동 재전환(**HTTP `200`**, `max=75.39ms`) |
| `16.24s` | `18:39:51.351` | `app-01` `docker compose start be` 복구 개시 (`23.76s` 총 **`96/96` HTTP `200`** 완주 및 Round-Robin 복귀) |

* **S1 근본 원인(Blameless) 및 개선 효과**: 단일 App 구성에서는 `be` 워커 1개 중단이 전면 서비스 불통(가용성 `0%`)으로 이어지나, Active-Active 2대 + 상태 외부화 + `proxy_next_upstream` 조합으로 장애 구간에서도 **가용성 `100.00%`, 실패 `0`건**(`app-02` `87`건 vs `app-01` `14`건 자동 분산 전환)을 유지했다.

#### (2) S4 보안 통제 · 시크릿 탐지 · DB 백업/복구 실측 (`evidence/data-firewall.txt`, `s4-secret-drill.txt`, `db-backup-restore.txt`)

| 단계 | 시각 (`KST`) | 검증 내용 및 실측 수치 | 목표 달성 |
| :--- | :--- | :--- | :---: |
| **S4-1 (방화벽)** | `18:41:08` | 외부 VPN 클라이언트(로컬 Mac)에서 `nc -vz -w 3 <DATA_IP>` `5432`/`6379`/`9100` 프로브 → 전부 `Operation timed out (exit=1)`, `DOCKER-USER` **`DROP 22 pkts (1,376 B)`** 확인 (App 경유 `health`는 `200 OK`) | **달성** |
| **S4-2 (시크릿)** | `18:41:51` | 레포 외부 `/tmp/s4-dummy-drill/leaked.env` 더미 PAT 생성 → `gitleaks dir` 탐지(`RuleID: github-pat`, `detect_exit=1`, `****` 마스킹) → 즉시 삭제 후 재스캔 **`no leaks found (rescan_exit=0)`** | **달성** |
| **S4-3 (DB 복구)** | `18:45:43` | 더미 행 `backup_sentinel` 삽입(`users=2`) → `./scripts/backup-db.sh` `pg_dump` **`0.525s` (`13,421 B`)** → `DELETE` 손실 재현(`count=0`) → `psql` 복원 **`RTO = 0.836s`**, **`RPO = 0`**(`count=1` 100% 복구) | **달성** |

---

### 2.6. AI 활용 방법 및 오류 수정 요약

본 과제는 Antigravity(Gemini)로 설계·구현·문서 초안을 작성하고 Claude 교차 감수를 병행하되, **사전 작업 규칙(토론 후 승인 실행, 시크릿 입력 금지)과 6단계 입·출구 검증 게이트(Entry/Exit Gate)** 아래 진행했다. 모든 결과물은 `terraform validate`, `conftest`(의도적 위반 5건 포함), `trivy config`, `gitleaks`, GitHub CI 5 Jobs, 실환경 `k6`/S1/S4 실험으로 교차 검증했으며, 발견·수정한 대표 사례는 [`ai-log.md`](../ai-log.md)에 상세 기록했다.

| 사례 | AI 초기 오류 / 누락 내용 | 검증 발견 경위 및 수정 조치 |
| :--- | :--- | :--- |
| **사례 1 (`cloud-init`)** | `user_data` in-place 변경 시 `cloud-init` 미재실행 | 인스턴스 교체(`destroy → apply`) 실행 및 OPA `user_data`/`expunge` 규칙 강제 |
| **사례 2 (`deploy.sh`)** | 레거시 배포 스크립트에 모니터링 스택, 동적 IP, `:9100` 방화벽 누락 | `render-configs.sh` 분리, 모니터링 배포 통합, `harden-data-fw.sh` `:9100` 허용 추가 |
| **사례 3 (우선순위·리다이렉트)** | `sshd` `99-*` 우선순위 밀림 및 `:80→:443` 시 `/nginx_status` 301 충돌 위험 | `01-hardening.conf` 선배치(`sshd -T` 확인) 및 `:80` 내부 `/nginx_status` 예외 구성 |
| **사례 4 (IP 풀 · 더미 패턴)** | Solid Cloud IP 재사용 시 `known_hosts` 충돌, `AKIA...EXAMPLE` Gitleaks 미탐지 | `deploy.sh` `ssh-keygen -R` 선처리 추가, 비실존 랜덤 PAT로 `detect_exit=1` 검증 |
| **사례 5 (포트·CI 정책)** | 문서/도식 `CORE` 포트(`50052` vs `50051`) 혼선 및 조직 CI 외부 Action 차단 | `docker-compose.yml` 호스트 `ports:` 제거로 내부 `:50051` 통일, 공식 `trivy` 컨테이너 채택 |
| **사례 6 (교차 감수 보완)** | 개발용 Dockerfile Trivy 4건, PDF `***` 기울임 충돌, 증빙 내 사설 IP 미마스킹 | 개발용 2개 `USER`/`HEALTHCHECK` 추가, 변환기 코드토큰 보호·`****` 교정, `<LB_IP>` 마스킹 |

---

### 2.7. 비용·상용화 검토 및 확장성

#### (1) 월 비용 및 사용자당 비용 추정

현재 실환경은 교내 **Solid Cloud** 무상 실습 자원(`4 VM`, `5 vCPU`, `10 GiB RAM`) 위에 구축되어 직접 과금 비용은 `0원`이다. 상용 클라우드(AWS 서울 `ap-northeast-2` 온디맨드 동급 사양 환산 가정: Small `1vCPU/2GB` ≈ `t3.small` ~`$0.026/h`, Medium `2vCPU/4GB` ≈ `t3.medium` ~`$0.052/h`, EBS gp3 `80GB` ~`$7.3/mo`, 월 아웃바운드 데이터 전송 가정 ~`$5/mo`) 기준 추정 비용은 다음과 같다.

| 구분 | 사양 · 수량 | 환산 월 비용 추정 (`USD`, 약 `730h/mo`) | 비고 |
| :--- | :--- | ---: | :--- |
| **Compute (`lb-fe`, `app-01,02`)** | `1 vCPU / 2 GiB` × 3 (`t3.small` 동급 가정) | `~$56.9 / mo` | Reserved/Savings Plan 시 ~35% 절감 |
| **Data (`data-01`)** | `2 vCPU / 4 GiB` × 1 (`t3.medium` 동급 가정) | `~$38.0 / mo` | RDS + ElastiCache 분리 시 관리형 비용 상승 |
| **Storage & Network** | 블록 스토리지 `80 GB` + 외부 전송/백업 | `~$12.3 / mo` | pre-gzip 91.5% 절감으로 Egress 대역폭 축소 |
| **합계 / 사용자당 비용** | **월 총 추정 인프라 비용** | **`~$107.2 / mo`** (약 15만 원) | **학부 200명 기준 인당 `~$0.54 / mo` (약 750원)**<br>**500명 확장 시 인당 `~$0.21 / mo`** |

* **비용 산출 상세 산식**: Compute `$0.026 × 730h × 3대 = $56.94`, Data `$0.052 × 730h × 1대 = $37.96`, Storage·Egress `$7.3 + $5.0 = $12.30`, 합계 `$107.20/월`. pre-gzip 캐싱으로 응답 페이로드를 `527 KB → 45 KB`(`-91.5%`)로 축소해 Egress 전송 비용과 컴퓨팅 노드 증설 필요성을 동시에 절감했다.

#### (2) 규모가 10배 커질 때 (`250 VU`, `~2,000 req/s`) 바뀌는 점과 위험 요소

| 위험 영역 | 10배 규모 시 병목·리스크 | 아키텍처 전환 방안 |
| :--- | :--- | :--- |
| **Edge LB (`lb-fe`)** | 단일 Nginx VM(`1 vCPU`)에서 HTTPS TLS 핸드셰이크·모니터링 경합 및 단일 장애점 | Managed L7 ALB + ACM 인증서 오프로딩 또는 `keepalived` VRRP Active-Standby 이중화, 모니터링 전용 노드 분리 |
| **Data (`data-01`)** | 단일 PostgreSQL·Redis 포화, AOF/덤프 I/O 경합 | Managed RDS(Multi-AZ + Read Replica), Redis Cluster 샤딩, 대용량 트레이스 S3 객체 스토리지 Presigned URL 오프로딩 복원 |
| **Nginx 버퍼 (`proxy_temp`)** | Stage 3 로그에서 200사이클 응답이 `proxy_buffers` 초과로 디스크 임시파일(`proxy_temp`) 기록 관측 | `proxy_buffers 16 16k; proxy_busy_buffers_size 32k;` 상향으로 디스크 I/O 제거 |
| **분산 토큰 Clock Skew** | Stage 3에서 노드 간 sub-second 시각 차로 `401` 4건(`0.04%`) 발생 | `simulation_token.py` `jwt.decode(..., leeway=5)` 적용 및 `chrony` 내부 NTP 계층 통일 |
| **관측성** | 메트릭·컨테이너 로컬 JSON 로그만으로는 분산 병목 구간(`BE`↔`CORE`↔`Redis`) 추적 한계 | Loki 로그 중앙 수집 + OpenTelemetry 분산 트레이싱 도입 |

---

## 3. 결론

### 3.1. 과제 수행 결론 및 기대 효과
본 과제에서는 교육용 RISC-V 웹 시뮬레이터 **ArchReactor**를 Solid Cloud 3-Tier 인프라로 재설계하고, `Terraform` + `render-configs.sh` + `deploy.sh` 기반 **완전 재현 가능한 코드형 인프라**(`destroy 2m31s → apply 1m07s`)를 구현했다. 특히 도메인 특성 분석을 통해 컴파일·시뮬레이션 이중 CPU 병목을 규명하고 **App 2중화 + 2단 Redis 캐싱(사전 gzip)** 을 적용해 처리량 **11.2배(`214.11 req/s`)**, `p(95)` 지연 **24.1배 단축(`172.69ms`)**, **가용성 `99.96%`** 를 달성했으며, `S1` 무중단 페일오버(`100.00%`)와 `S4` 이중 방화벽·시크릿 통제·DB 복구(`RTO 0.836s`, `RPO=0`) 및 CI/DevSecOps 전수 통과까지 검증했다.

### 3.2. 한계점 및 향후 과제
1. **단일 LB/Data VM 구조 해소**: Solid Cloud 쿼터 제약상 단일 노드로 운영한 `lb-fe`와 `data-01`을 상용/확장 환경에서는 VRRP/ALB 및 DB 이중화(Multi-AZ + WAL PITR)로 고도화해야 한다.
2. **Nginx 버퍼 및 JWT Clock Skew 튜닝**: Stage 3 로그에서 실측한 `proxy_temp` 디스크 버퍼링 경고와 `app-01` 간헐적 `401`(4건)은 각각 Nginx 버퍼 상향과 PyJWT `leeway=5`·`chrony` 동기화로 즉시 제거할 수 있다.
3. **백업 자동화 및 Pre-commit 강제화**: `scripts/backup-db.sh`를 `cron` + 외부 오브젝트 스토리지 전송으로 자동화하고 `gitleaks` pre-commit hook을 적용할 예정이다.

### 3.3. 참고 문헌
1. Andrew Waterman, Krste Asanović, *"The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA"*, UC Berkeley
2. David A. Patterson, John L. Hennessy, *"Computer Organization and Design RISC-V Edition"*, Morgan Kaufmann
3. Google SRE Book, *"Service Level Objectives & Postmortem Culture"* (SLI/SLO, Error Budget, Blameless Postmortem)
4. HashiCorp Terraform & Apache CloudStack Provider Documentation (`terraform-provider-cloudstack v0.7.0`)
5. Aqua Security Trivy (`v0.76.2`), Open Policy Agent Conftest (`v0.71.1`), Gitleaks (`v8.30.1`), Grafana k6 (`v2.4.0`) Documentation
6. 원본 팀 프로젝트 저장소: [DKU-ArchReactor](https://github.com/DKU-ArchReactor) (`FE`, `BE`, `CORE`, `TUTOR`) 및 캡스톤 최종 보고서 참고
