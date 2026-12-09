# 오픈소스 및 외부 코드 출처 (`THIRD_PARTY.md`)

## 1. 대상 애플리케이션 원 프로젝트 출처
| 항목 | 버전 / 기준 | 설명 | 출처 |
| :--- | :--- | :--- | :--- |
| **ArchReactor (`FE` / `BE` / `CORE` / `TUTOR`)** | 팀 프로젝트 원본 기반 Solid Cloud 이관본 | 교육용 RISC-V(RV32IM) 웹 컴파일·시뮬레이션·AI 튜터 플랫폼 애플리케이션 코드 (`app/`). 본 과제에서는 `DKU-ArchReactor` 원 저장소 트랙 코드를 단일 모노레포로 통합하고 Solid Cloud 3-Tier 인프라·CI·보안·사전 gzip 캐싱·관측성을 재구축함. | https://github.com/DKU-ArchReactor |

---

## 2. 인프라 · DevSecOps · 런타임 오픈소스 목록
| 이름 | 확인된 버전 | 용도 | 라이선스 | 출처 |
| :--- | :--- | :--- | :--- | :--- |
| **Terraform** | `1.10.5` | Solid Cloud(CloudStack) IaC 프로비저닝 | BSL 1.1 | https://github.com/hashicorp/terraform |
| **terraform-provider-cloudstack** | `0.7.0` | Apache CloudStack / Solid Cloud 리소스 프로바이더 | MPL-2.0 | https://github.com/cloudstack/terraform-provider-cloudstack |
| **Conftest (OPA)** | `0.71.1` (`OPA 1.21.1`) | HCL 기반 Terraform Policy as Code 검사 | Apache-2.0 | https://github.com/open-policy-agent/conftest |
| **Trivy** | `0.76.2` | Terraform · Dockerfile 설정 정적 보안 분석 및 시크릿 스캔 | Apache-2.0 | https://github.com/aquasecurity/trivy |
| **Gitleaks** | `8.30.1` | Git 커밋 이력 및 디렉토리 시크릿 유출 스캔 | MIT | https://github.com/gitleaks/gitleaks |
| **Nginx** | `nginx/1.31.10` (`nginx:alpine`) | Self-Signed TLS(`:443`) 종단, Round-Robin LB, Keepalive, 정적 서빙 | BSD-2-Clause | https://nginx.org |
| **Nginx Prometheus Exporter** | `1.3.0` | Nginx `/nginx_status` 메트릭 수집 | Apache-2.0 | https://github.com/nginxinc/nginx-prometheus-exporter |
| **PostgreSQL** | `16` (`postgres:16-alpine`) | 사용자·프로젝트·파일·빌드 메타데이터 영속 DB | PostgreSQL License | https://www.postgresql.org |
| **Redis** | `7` (`redis:7-alpine`) | 다중 App 노드 간 공유 아티팩트·컴파일·사전 gzip 시뮬레이션 캐시 | RSALv2 / SSPLv1 | https://github.com/redis/redis |
| **Prometheus** | `v2.55.1` | 5초 주기 시계열 메트릭 수집 서버 (`7d` 보존) | Apache-2.0 | https://github.com/prometheus/prometheus |
| **Grafana** | `11.3.0` | 인프라 및 HTTP 부하/자원 대시보드 시각화 | AGPL-3.0 | https://github.com/grafana/grafana |
| **Node Exporter** | `v1.8.2` | 4개 호스트 CPU·메모리·네트워크 메트릭 수집 | Apache-2.0 | https://github.com/prometheus/node_exporter |
| **k6** | `v2.4.0` | HTTP/HTTPS 25 VU 부하 테스트 CLI 도구 | AGPL-3.0 | https://github.com/grafana/k6 |
| **React / Vite / Monaco Editor / Tailwind CSS** | `19.2.0` / `7.3.1` / `0.55.1` / `4.2.4` | 프론트엔드 SPA, 웹 코드 에디터 및 UI 번들러 (`app/FE`) | MIT | https://react.dev · https://vite.dev |
| **FastAPI / Gunicorn / Uvicorn / SQLAlchemy / PyJWT** | `0.115.6` / `23.0.0` / `0.34.0` / `2.0.36` / `2.10.1` | 백엔드 REST API, 멀티 워커 ASGI 서버, ORM, JWT 인증 (`app/BE`) | MIT / BSD | https://pypi.org |
| **gRPC (`grpcio`) / Protobuf** | `1.76.0` / `6.33.5` | `BE`↔`CORE`·`TUTOR` 내부 RPC 통신 직렬화 | Apache-2.0 / BSD-3 | https://grpc.io |

---

## 3. 라이선스 조건 확인 사항 (BSL / AGPL / RSALv2·SSPLv1)
- **k6 (`AGPL-3.0`)**: 소스를 수정·재배포하거나 네트워크 서비스로 호스팅하지 않고, 로컬 CLI 실행 바이너리로 부하 테스트 스크립트(`tests/k6-load.js`)만 실행하므로 AGPL 소스 공개 의무 조건에 해당하지 않음.
- **Grafana (`AGPL-3.0`)**: 공식 배포 이미지(`grafana/grafana:11.3.0`)를 수정 없이 내부 관측성 대시보드 용도로만 실행함.
- **Redis (`RSALv2 / SSPLv1`)**: 상용 매니지드 Redis 서비스 호스팅 목적이 아닌 교내 실습 인프라의 내부 캐시 용도로 사용하므로 제한 조건에 위배되지 않음.
- **Terraform (`BSL 1.1`)**: 상용 경쟁 제품·임베딩 서비스 제공이 아닌 개인 과제 인프라 프로비저닝 도구로 사용함.
- **DKU-ArchReactor 원본 코드**: 본인이 대표자로 참여한 기존 캡스톤 팀 프로젝트 원본 출처를 `README.md`, `THIRD_PARTY.md`, `docs/REPORT.md`에 명시하였으며, 실제 개인정보 없이 테스트용 계정만 사용하여 검증함.
