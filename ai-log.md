# AI 활용 기록 (`ai-log.md`)

## 1. 활용 범위 및 사전 설계·지침
- **활용 도구**: Antigravity (Gemini) · 교차 감수: Claude
- **사전 작업 규칙 및 6단계 검증 게이트 지침**:
  - 모든 세션 작업 전 먼저 설계·범위를 토론·확정하고, 사용자의 명시적 승인 이후에만 실제 실행으로 전환함.
  - `.env`, `*.tfvars`, `*.tfstate`, API 키, 비밀번호, SSH 개인키 등 실제 시크릿은 AI 대화와 Git 커밋에 입력하지 않고 `.gitignore` 및 `.example` 템플릿으로만 관리함.
  - 전체 작업을 6단계로 분할하고, 매 단계 시작(`Entry Gate`)·완료(`Exit Gate`) 검증을 통과한 뒤에만 다음 단계로 진행함.
- **AI에게 맡긴 작업 범위**:
  - 기존 레거시 `infra` 트랙 전수 감사 및 과도한 엔지니어링을 배제한 100점+가산점 기준 아키텍처 다이어트 계획 수립
  - 모노레포 통합(`BE`, `CORE`, `FE`, `TUTOR`), Terraform IaC 및 Conftest(OPA) 정책 규칙 작성
  - 동적 IP 렌더링(`render-configs.sh`), 원클릭 배포(`deploy.sh`), 데이터 계층 방화벽(`harden-data-fw.sh`), 5-Job GitHub CI 작성
  - 실환경 배포 및 부하·장애·보안 재현 검증(`destroy`→`apply`, `k6` 3단계, `S1`·`S4`), Blameless 포스트모템 및 최종 보고서 초안 작성

---

## 2. AI 결과 확인 및 검증 방법
1. **정적·정책·시크릿 교차 검증**: `terraform fmt -check`, `terraform validate`, `conftest test --parser hcl2` (정상 20건 통과 + 의도적 위반 샘플 5건 차단 확인), `trivy config` (Terraform + Dockerfile 3종 0건), `gitleaks git/dir`, `bash -n scripts/*.sh`
2. **자동화 CI 검증**: `.github/workflows/ci.yml` 5개 Job (`infra-sec`, `fe-ci`, `be-ci`, `core-ci`, `tutor-ci`) 전수 통과 확인
3. **실환경 배포·정량 실측 검증**: Solid Cloud 실제 4-VM `destroy` (`2m31s`) → `apply` (`1m07s`) 재생성, `./scripts/deploy.sh` 원클릭 배포, E2E/Round-Robin/Prometheus `6/6 up`, `k6` 3단계 및 S1/S4 실측 수치로 보고서 값 대조 검증

---

## 3. AI가 틀렸거나 보완이 필요했던 사례 및 수정 내역 (6건)

### 사례 1. `cloudstack_instance` `user_data` in-place 변경 시 `cloud-init` 미재실행
- **원인/오류**: 초기 Terraform 구성 시 `cloud-init`(`user_data`)에 `ssh_authorized_keys`가 누락되어 SSH 접속이 거부되었고, `user_data`만 수정해 `terraform apply`를 다시 실행했으나 CloudStack 프로바이더가 in-place 속성 갱신으로만 처리해 `cloud-init`이 재실행되지 않음.
- **수정 내역**: 인스턴스를 교체(`destroy` 후 `apply` 또는 `-replace`)하여 최초 부팅 시 `cloud-init`이 정상 실행되도록 조치하고, Policy as Code에 `user_data` 및 `expunge = true` 필수 규칙을 명시해 재발을 방지함.

### 사례 2. 레거시 `deploy.sh`의 모니터링 스택 누락 · 고정 IP 하드코딩 · `:9100` 방화벽 누락
- **원인/오류**: AI가 초기에 작성했던 레거시 `deploy.sh`를 전수 검수한 결과 ① `config/monitoring` 스택 배포가 빠져 있고, ② `nginx.conf`·`prometheus.yml`·`deploy.sh`에 `10.0.10.x` IP가 하드코딩되어 `destroy` 후 재배포 시 통신이 깨지며, ③ `harden-data-fw.sh`에서 `ufw default deny incoming` 적용 시 `lb-fe`의 `node-exporter(:9100)` 스크래핑 허용 규칙이 빠져 있었음.
- **수정 내역**: `scripts/render-configs.sh`로 `terraform output -json` 기반 `.tmpl` 렌더링을 분리하고, `deploy.sh`에 모니터링 배포·동적 `.env` 조합을 추가했으며, `harden-data-fw.sh`에 `lb-fe` 출발지 `9100/tcp` 허용 규칙을 추가해 Prometheus `6/6 up`을 달성함.

### 사례 3. Ubuntu `sshd_config.d` 우선순위 함정 및 `/nginx_status` HTTPS 리다이렉트 충돌
- **원인/오류**: Ubuntu `sshd`는 `Include /etc/ssh/sshd_config.d/*.conf`에서 `first-match-wins` 규칙을 따르므로 `99-hardening.conf`는 `50-cloud-init.conf`에 밀려 비밀번호 차단이 무력화될 수 있음. 또한 Nginx `:80` 전체를 `:443`으로 301 리다이렉트하면 `nginx-exporter`의 `http://<LB_IP>/nginx_status` 수집이 깨질 위험이 있었음.
- **수정 내역**: `main.tf` `cloud-init` 설정 파일명을 `01-hardening.conf`로 앞당겨 `sshd -T`에서 `passwordauthentication no` 적용을 실측 검증했고, `nginx.conf.tmpl` `:80` 블록에 내부 대역 전용 `location = /nginx_status` 예외를 리다이렉트보다 우선 배치함.

### 사례 4. Solid Cloud IP 풀 재사용 시 `known_hosts` 충돌 및 `gitleaks` 더미 패턴 미탐지
- **원인/오류**: ① 실환경 재생성 과정에서 VM 4대를 `destroy` 후 `apply`로 재생성하자 CloudStack IP 풀에서 기존 IP가 새 호스트 키로 재할당되어 `deploy.sh`의 `StrictHostKeyChecking=accept-new` SSH 접속이 호스트 키 불일치로 실패함. ② `S4-2` 모의 시크릿 훈련에서 AI가 처음 제시한 예시 키(`AKIAIOSFODNN7EXAMPLE`)는 `gitleaks 8.30.1`의 기본 allowlist/엔트로피 기준으로 통과해 탐지 실패가 발생함.
- **수정 내역**: ① `scripts/deploy.sh` 0단계에 `ssh-keygen -R "$ip"`를 추가해 재생성 시 자동 갱신되도록 수정했고, ② `S4-2` 훈련은 비실존 랜덤 PAT 포맷으로 교정하여 실제 `detect_exit=1` 탐지 및 삭제 후 `0 leaks`를 검증함.

### 사례 5. `REPORT.md` gRPC 포트 표기 불일치 및 조직 CI 정책 차이
- **원인/오류**: 기존 문서 표(`:50052`)와 도식(`:50051`)의 `CORE` gRPC 포트 표기가 Docker Compose 호스트 매핑 때문에 혼선되었고, `DKU-ArchReactor` 조직 레포에서는 외부 Action(`trivy-action`)이 차단되는 정책 이슈가 있었음.
- **수정 내역**: `config/app/docker-compose.yml`에서 불필요한 `core`/`tutor` 호스트 `ports:` 노출을 제거해 Docker 내부 `:50051` 통신으로 통일·보안 강화했고, 개인 모노레포 CI에서는 공식 `aquasec/trivy:0.76.2` 컨테이너 및 바이너리 검증으로 통합 CI 5개 Job 전수 통과를 달성함.

### 사례 6. 개발용 Dockerfile Trivy 탐지 · PDF 마크다운 강조 충돌(`***`) 및 증빙 사설 IP 잔존
- **원인/오류**: 2차 교차 감수에서 ① 실배포용(`Dockerfile.prod`, `Dockerfile.server`)과 별개로 `app/BE/Dockerfile`, `app/CORE/Dockerfile`에 non-root `USER`와 `HEALTHCHECK`가 빠져 루트 전체 `trivy config .` 스캔 시 4건(HIGH 2, LOW 2)이 탐지되었고, ② `REPORT.md`의 `` `***` `` 마스킹 표기가 변환 스크립트 bold/italic 정규식과 충돌해 PDF 12쪽 표가 기울임체로 깨졌으며, ③ 텍스트 증빙(`evidence/*.txt`) 내 사설 IP(`10.0.10.x`)가 미마스킹 상태였음.
- **수정 내역**: ① 개발용 `app/BE/Dockerfile`, `app/CORE/Dockerfile`에도 non-root `USER`와 `HEALTHCHECK`를 추가해 루트 전체 `trivy config .` 스캔 `0 Misconfigurations`를 달성하고, ② 변환 스크립트에서 인라인 코드 토큰을 먼저 보호하도록 고치고 `` `****` ``로 교정해 PDF 렌더링 깨짐을 제거했으며, ③ 텍스트 증빙 내 구체 사설 IP를 `<LB_IP>`, `<APP01_IP>`, `<APP02_IP>`, `<DATA_IP>`로 마스킹함.
