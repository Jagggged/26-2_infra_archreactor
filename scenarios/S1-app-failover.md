# 시나리오 S1: App 노드(`app-01`) 장애 발생 및 무중단 페일오버 대응

## 1. 요약 (Summary)
- **시나리오 유형**: `S1 장애` — 새벽/실습 중 애플리케이션 서버 일부(`archreactor-app-01`) 프로세스 중단 상황 재현
- **일시**: `2026-12-09 18:39:35 ~ 18:39:58 KST` (`09:39:35 ~ 09:39:58 UTC`)
- **대응 목표**: 단일 App VM 장애 시 Nginx 리버스 프록시 자동 우회(`proxy_next_upstream`)를 통해 **가용성 `>= 99%` 유지** 및 **5분 이내 복구**
- **결과 요약**: `250ms` 간격 연속 헬스 프로브 **총 `96 / 96`건 HTTP `200 OK` (가용성 `100.00%`, 실패 `0`건)**, 최대 지연 `75.39ms` (`p95 = 53.95ms`)로 무중단 페일오버 및 자동 복귀 달성
- **증빙 로그**: [`evidence/s1-failover.txt`](../evidence/s1-failover.txt)

---

## 2. 영향 범위 (Impact)
- **서비스 영향**: 클라이언트 HTTP 요청 실패 **0건 (`0.00%` 오류율)**. Nginx가 `app-01` 연결 거부(`111: Connection refused`) 또는 연결 끊김(`104: Connection reset by peer`)을 감지한 순간 동일 요청을 `app-02`로 즉시 재시도하여 사용자 체감 중단 없음.
- **트래픽 편중**: 장애 구간(`~10초`) 동안 활성 App 용량이 `2대 → 1대`로 절반 축소되어 전체 트래픽이 `app-02`에 집중됨(2분 관측 창 기준 `app-02` `87`건 vs `app-01` `14`건).
- **지연 변화**: 평시 `p50 = 42.34ms` 대비 업스트림 재탐색·재시도 순간 최대 `75.39ms` (`+33.05ms`)까지 일시 상승했으나 SLO(`p95 < 500ms`) 이내 유지.

---

## 3. 타임라인 (Timeline, `2026-12-09`)

| 경과 (`t`) | 시각 (`KST`) | 관측 지표 / 로그 / 조치 내용 |
| :--- | :--- | :--- |
| `0.00s` | `18:39:35.155` | `250ms` 간격으로 `GET https://<LB_IP>/api/v1/health` 연속 프로브 시작 (`36~54ms` 안정 응답) |
| `5.01s` | `18:39:40.113` | **[장애 주입]** `app-01` 호스트에서 `docker compose kill be` 실행 지시 |
| `6.00s` | `18:39:41.173` | Nginx 에러 로그에 `104: Connection reset by peer` 및 `111: Connection refused` 기록 (`max_fails=2` 도달 → `upstream server temporarily disabled`) |
| `6.24s` | `18:39:41.349` | `app-01` `archreactor-be` 강제 종료 완료; `proxy_next_upstream`으로 `app-02` 즉시 우회(`lat=61.15ms`, **HTTP `200`**) |
| `11.51s` | `18:39:46.689` | `fail_timeout=5s` 만료에 따른 Nginx 수동 재탐색(`09:39:47Z` `Connection refused`) 후 즉시 `app-02` 재전환(`lat=75.39ms`, **HTTP `200`**) |
| `16.24s` | `18:39:51.351` | **[복구 개시]** `app-01`에서 `docker compose start be` 실행 |
| `16.87s` | `18:39:51.979` | `be` 기동 명령 반환; 기동 완료 전 `09:39:53Z` 재탐색 1회 후에도 `app-02` 우회로 HTTP `200` 유지 |
| `23.76s` | `18:39:58.918` | `96`회 연속 프로브 종료(**`96/96` HTTP `200`**). 직후 `app-01` `archreactor-be` `(healthy)` 전환 및 `app-01`↔`app-02` Round-Robin 복귀 확인 |

---

## 4. 근본 원인 분석 (Root Cause — Blameless)
- **Trigger (직접 계기)**: `app-01` 노드의 백엔드 프로세스(`archreactor-be`)가 런타임 OOM, 프로세스 크래시 또는 배포 중단과 동일한 형태로 예기치 않게 종료됨.
- **Latent (잠재 구조)**: 단일 App 노드(`1대`) 구성에서는 FastAPI/Gunicorn 워커 프로세스 1개 종료가 곧바로 전체 서비스 전면 중단(SPOF)으로 직결됨.
- **Amplifier / Mitigator (확대/완화 요인)**:
  - **완화 요인 1**: `terraform/main.tf`의 `cloudstack_instance.app` (`count = 2`)로 컴퓨팅 계층을 Active-Active 2대(`app-01`, `app-02`)로 이중화하고 세션 상태/캐시를 중앙 `data-01`(PostgreSQL/Redis)로 외부화해 무상태(Stateless) 전환이 가능함.
  - **완화 요인 2**: `config/lb/nginx.conf.tmpl`의 `max_fails=2 fail_timeout=5s`, `proxy_connect_timeout 2s`, `proxy_next_upstream error timeout http_502 http_503 http_504` 설정이 단일 실패를 클라이언트에 전파하지 않고 즉시 정상 노드로 재라우팅함.

---

## 5. 조치 내용 및 인프라/설정 반영 내역
- **아키텍처·Terraform 기반 이중화** (`terraform/main.tf`):
  - `app_count = 2` 기본값으로 `archreactor-app-01`, `archreactor-app-02` 분리 배포(`expunge = true`, 각 `1 vCPU / 2 GiB`).
- **Nginx 로드밸런서 페일오버 구성** (`config/lb/nginx.conf.tmpl`):
  ```nginx
  upstream archreactor_backend {
      server __APP01_IP__:8000 max_fails=2 fail_timeout=5s;
      server __APP02_IP__:8000 max_fails=2 fail_timeout=5s;
      keepalive 32;
  }
  # location /api/ & /auth/
  proxy_connect_timeout 2s;
  proxy_next_upstream error timeout http_502 http_503 http_504;
  ```
- **자동 프로세스 복구 정책** (`config/app/docker-compose.yml` 및 각 `Dockerfile`):
  - `be`, `core`, `tutor` 컨테이너 모두 `config/app/docker-compose.yml`에 `restart: unless-stopped`를 적용하고, 각 이미지(`app/BE/Dockerfile.prod`, `app/CORE/Dockerfile.server`, `app/TUTOR/Dockerfile`)의 `HEALTHCHECK`로 상태 이상을 감지.

---

## 6. 대응 전후 수치 비교

| 지표 | 단일 App 미이중화 (`Stage 1` 실측 + 중단 시나리오) | 이중화 + Nginx 페일오버 적용 (실측) | 개선 효과 |
| :--- | :--- | :--- | :--- |
| **부하·장애 구간 가용성** | 평시 피크 `79.04%` (`k6-before.txt`: `20.96%` `429` 실패, `p95=4.17s`), `be` 중단 시 `0.00%` 불통 | **`100.00%`** (`96 / 96` HTTP `200`) | **병목 해소 및 무중단 서비스 유지** |
| **요청 실패율** | `100.00%` | **`0.00%`** (`0`건 실패) | SLO(`>= 99%`) 초과 달성 |
| **페일오버 지연 (`p95` / `max`)** | 타임아웃/불통 (`N/A`) | `p95 = 53.95ms` / `max = 75.39ms` | 사용자 인지 불가 수준 |
| **업스트림 격리·재진입 주기** | 수동 개입 필요 | `2`회 실패 격리 / `5s` 주기 자동 복귀 | `fail_timeout=5s` 실측 입증 |

---

## 7. 재발 방지책 및 향후 개선 (Action Items)
1. **Prometheus + Grafana 알림 규칙 추가**: `up{job="node"} < 4` 또는 `rate(nginx_http_requests_total[1m])` 급변 시 즉시 경보해 1대 운영 상태가 장기화되지 않도록 대응.
2. **`proxy_next_upstream` 재시도 정책 보수화**: 현 `/api/v1/health`, `/api/v1/build/compile`, `/api/v1/simulation/run` 조회·연산성 API뿐 아니라 비멱등(`POST /auth/signup` 등) 쓰기 요청이 증가할 경우 `non_idempotent` 구분 적용 검토.
3. **고도화 시 `keepalived` VRRP 또는 전용 LB + 3 App 노드 확장**: 본 과제 쿼터(8 vCPU)에서는 단일 `lb-fe`와 2 App 노드를 선택했으나, 상용화 시 3대 이상의 App 노드와 Multi-LB 구성으로 `N+1` 여유 용량 확보.
