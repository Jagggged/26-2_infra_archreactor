# 시나리오 S4: 데이터 계층 보안 통제 · 시크릿 유출 대응 · DB 백업/복구

## 1. 요약 (Summary)
- **시나리오 유형**: `S4 보안 사고` — 비정상 내부망 포트 접근, 실수로 인한 시크릿 노출 위험, 데이터 삭제/손실 사고 복합 재현 및 대응
- **일시**: `2026-12-09 18:40 ~ 18:46 KST` (`09:40 ~ 09:46 UTC`)
- **대응 목표**:
  1. 데이터 계층(`data-01`) DB(`5432`)·Redis(`6379`)·Exporter(`9100`) 비인가 접근 100% 차단
  2. 더미 시크릿 탐지 및 레포·이력 클린 상태 유지 (`0 leaks`)
  3. PostgreSQL 백업/복구 **RTO `<= 60s`**, 백업 시점 대비 **RPO `= 0`** 달성
- **결과 요약**:
  - `nc` 외부 프로브 3개 포트 전부 타임아웃 차단 (`DOCKER-USER DROP 22 pkts`)
  - 더미 PAT `gitleaks dir` 100% 탐지(`exit=1`) 후 삭제 재스캔 `0 leaks`
  - `scripts/backup-db.sh` 백업 **`0.525s`**(`13,421 bytes`), `DELETE` 유실 후 `psql` 복원 **`RTO = 0.836s` · `RPO = 0`**
- **증빙 로그**: [`evidence/data-firewall.txt`](../evidence/data-firewall.txt), [`evidence/s4-secret-drill.txt`](../evidence/s4-secret-drill.txt), [`evidence/db-backup-restore.txt`](../evidence/db-backup-restore.txt)

---

## 2. 영향 범위 (Impact)
- **S4-1 (방화벽 격리 검증)**: 비인가 VPN 클라이언트(로컬 Mac)의 DB/Redis/Exporter 직접 접속 시도는 커널 레벨에서 전량 폐기(Drop)되었으며, 정상 허용 목록(`app-01`, `app-02`, `lb-fe`) 경유 서비스 API(`/api/v1/health`)는 중단 없이 `HTTP 200` 유지.
- **S4-2 (더미 시크릿 훈련)**: Git 저장소 외부 `/tmp/s4-dummy-drill`에서만 비실존 더미 PAT를 생성·검증해 실제 저장소 커밋 이력과 제출물(`evidence/`) 오염 `0건`.
- **S4-3 (DB 백업·복구)**: 인위적 `backup_sentinel` 행 삽입 후 `DELETE`로 논리적 데이터 손실을 재현하고 즉시 복원했으며, 작업 완료 후 더미 행을 정리해 실제 사용자 개인정보(`PII`) 노출 없이 검증 완료.

---

## 3. 타임라인 (Timeline, `2026-12-09`)

| 시각 (`KST`) | 세부 단계 | 실행 내용 및 관측 결과 |
| :--- | :--- | :--- |
| `18:41:08` | **S4-1** | 외부 VPN 클라이언트(로컬 Mac)에서 `nc -vz -w 3 <DATA_IP>` `5432`/`6379`/`9100` 프로브 → 전부 `Operation timed out (exit=1)` |
| `18:41:12` | **S4-1** | `data-01` `UFW` 상태 및 `iptables -L DOCKER-USER -n -v` 점검 → `DROP 22 pkts (1376 bytes)` 확인, App 경유 `https://<LB_IP>/api/v1/health` 200 정상 |
| `18:41:51` | **S4-2** | `/tmp/s4-dummy-drill/leaked.env`에 가짜 PAT 작성 → `gitleaks dir` 탐지(`RuleID: github-pat`, `detect_exit=1`) → 증빙(`***` 마스킹) 기록 후 즉시 삭제(`rescan_exit=0`) |
| `18:45:43` | **S4-3** | 사전 점검(`users=1`) 후 더미 행 `backup_sentinel` 삽입(`total_users=2`) |
| `18:45:45` | **S4-3** | `./scripts/backup-db.sh` 실행 → `pg_dump --clean --if-exists` **`0.525s`** 완료 (`13,421 bytes`) |
| `18:45:47` | **S4-3** | `DELETE FROM users WHERE user_id='backup_sentinel'`로 논리적 삭제 장애 재현(`sentinel_count=0`, `total_users=1`) |
| `18:45:48` | **S4-3** | `psql -v ON_ERROR_STOP=1` 복원 실행 → **`RTO = 0.836s`**, `sentinel_count=1`·`total_users=2` 복구(**`RPO = 0`**) |
| `18:45:49` | **S4-3** | 테스트 `sentinel` 정리(`users=1`), HTTPS 헬스체크 `ok` 및 `.sql` 덤프 내 개인정보 없음 검증 |

---

## 4. 근본 원인 분석 (Root Cause — Blameless)
- **Trigger**: ① Shared Network 특성상 동일 VPN 대역 내 다른 호스트가 DB/Redis 포트에 접근을 시도할 위험, ② 개발자의 실수로 `.env`·더미 키가 커밋되거나, ③ 운영자의 실수(`DELETE`/트랜잭션 오류)로 데이터 행이 손실될 위험.
- **Latent (잠재 함정)**:
  - Docker는 컨테이너 포트를 게시(`-p 5432:5432`)할 때 `PREROUTING` `nat` 규칙으로 트래픽을 우회시키므로 **UFW `INPUT` 규칙만으로는 컨테이너 포트 외부 접속을 막을 수 없음**.
  - Ubuntu `sshd`는 `Include /etc/ssh/sshd_config.d/*.conf`에서 `first-match-wins` 규칙을 따르므로 파일명이 `50-cloud-init.conf`보다 뒤(`99-*`)에 있으면 비밀번호 인증 차단이 무시될 수 있음.
  - 1차 S4-2 테스트에서 `AKIAIOSFODNN7EXAMPLE` 같은 공지된 예시 키는 `gitleaks` 기본 allowlist/엔트로피 기준으로 통과해 가짜 시크릿 패턴 선정 기준도 검증이 필요했음.
- **Mitigator**: `DOCKER-USER` 커널 체인 직접 통제 + `01-hardening.conf` 우선순위 선점 + `gitleaks` 2중 게이트(로컬 + GitHub CI) + `--clean --if-exists` 원스톱 백업/복구 스크립트.

---

## 5. 조치 내용 및 인프라/설정 반영 내역
1. **SSH 및 호스트/컨테이너 이중 방화벽** (`terraform/main.tf`, `scripts/harden-data-fw.sh`):
   - `cloud-init`으로 `/etc/ssh/sshd_config.d/01-hardening.conf`를 최우선 배치(`PasswordAuthentication no`, `PermitRootLogin no`).
   - `data-01`에서 `ufw` (`app-01/02`→`5432,6379`, `lb-fe`→`9100`만 허용) + `/usr/local/sbin/archreactor-docker-fw.sh`로 `DOCKER-USER` 화이트리스트 외 패킷 `DROP` 적용 및 `archreactor-docker-fw.service`로 재부팅 후 영속화.
2. **시크릿 스캔 및 CI 자동 차단** (`.gitignore`, `.github/workflows/ci.yml`):
   - `*.tfvars`, `*.tfstate*`, `.env`, `*.pem`, `*.key` 및 동적 렌더링 파일(`nginx.conf`, `prometheus.yml`, `docker-compose.yml`)을 `.gitignore`로 원천 차단하고, Push 시 `infra-sec` Job에서 `gitleaks git/dir` + `conftest` + `trivy config`를 강제 실행.
3. **동적 DB 백업 스크립트** (`scripts/backup-db.sh`):
   - `terraform output -raw data_ip`를 동적으로 조회해 `pg_dump -U archreactor -d archreactor --clean --if-exists`로 원클릭 백업 수행.

---

## 6. 대응 전후 수치 비교

| 검증 항목 | 취약 상태 (방어 미적용) | 하드닝·대응 적용 후 (실측) | 목표 대비 결과 |
| :--- | :--- | :--- | :--- |
| **비인가 DB/Redis/Exporter 접속** | UFW만 적용 시 `5432/6379` 컨테이너 직접 노출 위험 | `5432`/`6379`/`9100` **전부 타임아웃 차단**, `DOCKER-USER DROP 22 pkts` | **비인가 접근 `0%`** |
| **SSH 인증** | 기본 클라우드 설정 시 비밀번호 시도 위험 | `PermitRootLogin no`, `PasswordAuthentication no` (`01-hardening.conf`) | 공개키 외 차단 (`Permission denied (publickey)`) |
| **시크릿 유출 탐지/클린** | 육안 확인 의존 (커밋 이력 잔존 위험) | 더미 PAT **100% 탐지(`exit=1`)**, 저장소/증빙 **`0 leaks`** | 감점 0건 보장 |
| **DB 백업 및 복구 시간** | 수동 명령·IP 하드코딩 | `pg_dump` `0.525s` / `psql` 복원 **`RTO = 0.836s`** / **`RPO = 0`** | 목표(`RTO <= 60s`) 대비 **약 71배 여유** |

---

## 7. 재발 방지책 및 향후 개선 (Action Items)
1. **주기적 백업 자동화**: 현재 수동 실행하는 `./scripts/backup-db.sh`를 `data-01` 또는 별도 백업 스토리지로 `cron` 주기 실행하고, 장기적으로 WAL 아카이빙(PITR)을 도입해 `RPO = 0` 범위를 장애 직전 트랜잭션까지 확장.
2. **Pre-commit Hook 도입**: 로컬 커밋 전 `gitleaks protect --staged`를 훅으로 추가해 커밋 이력 오염을 CI 이전 단계에서 원천 차단.
3. **데이터 계층 전송·저장 보안 강화**: 상용 전환 시 Private VPC 격리 네트워크 + Redis `requirepass`/TLS 및 PostgreSQL TLS 연결 활성화 검토.
