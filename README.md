# gallery-ec2

Gallery 서비스를 Terraform으로 AWS에 배포하는 IaC 최종 실습 저장소다. 애플리케이션은 EC2 Auto Scaling Group에서 실행되고, ALB · RDS(MariaDB) · S3를 함께 사용한다. 인프라 변경은 GitHub Actions가 PR에서 검사(plan)하고, 병합되면 dev → prod 순서로 배포(apply)한다.

> 같은 서비스를 EKS로 배포하는 구성은 `gallery-eks` 저장소다.

---

## 1. 프로젝트 구조

### 한눈에 보기

이 저장소는 크게 세 부분으로 나뉜다.

| 디렉터리 | 무엇인가 | 누가 쓰나 |
|------|------|------|
| `app/` | Gallery 애플리케이션 소스(Spring Boot) | EC2 인스턴스가 기동할 때 받아서 빌드 · 실행한다 |
| `infra/` | AWS 인프라를 만드는 Terraform 코드 | 사람(로컬)과 GitHub Actions가 실행한다 |
| `.github/` | CI/CD 워크플로와 리뷰어 지정 | GitHub가 PR · 병합 때 실행한다 |

```text
gallery-ec2/
├── app/                               애플리케이션 소스
├── infra/                             Terraform 코드
│   ├── bootstrap/                     ① state 버킷
│   ├── global/                        ② GitHub Actions용 AWS 권한
│   └── core/                          ③ Gallery 서비스 인프라
├── .github/
│   ├── CODEOWNERS                     infra/ · .github/ 변경의 리뷰어
│   └── workflows/
│       ├── infra.core.review.yml      PR을 열면: 코드 검사 + plan
│       └── infra.core.deploy.yml      PR을 병합하면: dev 배포 → 승인 → prod 배포
└── tools/
    └── fmt.sh                         infra 전체 코드 정렬(terraform fmt)
```

### infra는 왜 세 개로 나뉘어 있나

`infra/` 아래 세 디렉터리는 **각각 따로 실행하는 Terraform 프로젝트**다. 디렉터리마다 `terraform init` · `apply` 를 따로 하고, state(Terraform이 만든 리소스를 기억하는 파일)도 따로 가진다.

나누는 기준은 **언제 만들고 언제 지우는가**다. 한 번 만들어 두고 계속 쓰는 것과, 실습할 때마다 만들고 지우는 것을 한 프로젝트에 두면, dev 환경을 지울 때 state 버킷이나 CI 권한까지 함께 지워진다.

| | ① `bootstrap` | ② `global` | ③ `core` |
|------|------|------|------|
| 만드는 것 | state를 저장할 S3 버킷 | GitHub Actions가 AWS에 로그인할 OIDC provider와 IAM 역할 | VPC · ALB · RDS · S3 · EC2(ASG) |
| 언제 만드나 | 맨 처음 한 번 | bootstrap 다음 한 번 | 환경(dev · prod)마다, 필요할 때마다 |
| 언제 지우나 | 실습을 완전히 끝낼 때 | 실습을 완전히 끝낼 때 | 실습을 마칠 때마다 (과금) |
| 누가 배포하나 | 사람(로컬) | 사람(로컬) | GitHub Actions (처음에는 로컬도 가능) |
| state 위치 | 로컬 파일 `infra/bootstrap/terraform.tfstate` | 버킷의 `global/terraform.tfstate` | 버킷의 `ec2/core/dev/…` · `ec2/core/prod/…` |

세 프로젝트는 앞 단계가 만든 것을 뒤 단계가 사용한다. 그래서 **배포는 ① → ② → ③, 삭제는 ③ → ② → ①** 순서다.

```text
① bootstrap ──(state 버킷)──▶ ② global ──(CI 역할)──▶ ③ core
   로컬 state                    state를 버킷에 저장      state를 버킷에 저장
                                                        GitHub Actions가 역할로 배포
```

- **① 버킷은 왜 로컬 state인가:** state를 버킷에 저장하려면 버킷이 먼저 있어야 한다. 버킷을 만드는 프로젝트 자신은 그 버킷에 state를 둘 수 없으므로 로컬 파일을 사용한다.
- **② 역할은 왜 사람이 만드나:** GitHub Actions는 이 역할이 있어야 AWS에 접근할 수 있다. 아직 없는 역할로 역할을 만들 수는 없으므로, 처음 한 번은 사람이 로컬에서 만든다.
- **③만 자주 만들고 지운다:** NAT Gateway · RDS · ALB는 시간 단위로 과금된다. ① · ②는 거의 과금되지 않으므로 남겨 두고, 실습마다 ③만 배포 · 삭제한다.

### `infra/core` 안의 구성

`core` 는 하나의 Terraform 프로젝트로 dev와 prod 두 환경을 배포한다. **코드는 같고, 환경마다 다른 값과 state 위치만 파일로 분리**했다.

```text
infra/core/
├── main.tf · locals.tf · variables.tf · outputs.tf · providers.tf   공통 코드
├── terraform.tfvars          두 환경 공통 값 (포트, 배포 버전)
├── env.dev.tfvars            dev 값 (t3.small, 1대)
├── env.prod.tfvars           prod 값 (t3.large, 2대)
├── env.dev.backend.hcl       dev state 위치 (core/dev/terraform.tfstate)
├── env.prod.backend.hcl      prod state 위치 (core/prod/terraform.tfstate)
├── .tflint.hcl               tflint 규칙 설정
└── modules/                  Gallery 전용 모듈 (계층별)
    ├── network/              VPC · 서브넷 · NAT Gateway
    ├── platform/             ALB · RDS(MariaDB) · S3 버킷
    └── workload/             Launch Template · Auto Scaling Group · 인스턴스 IAM
```

모듈은 **인프라 계층**으로 나눈다. 아래 계층이 만든 값을 위 계층이 받아 사용한다.

```text
network  ──(VPC, 서브넷)──▶  platform  ──(ALB 대상 그룹, DB 주소, 버킷)──▶  workload
```

- `network`: 서비스가 실행될 네트워크. 다른 계층의 기반이다.
- `platform`: 서비스가 사용하는 공용 기반. 트래픽 진입(ALB)과 데이터 저장(RDS · S3)을 담당한다.
- `workload`: 서비스 자체. EC2 인스턴스가 `app/` 을 빌드해 실행하고, ALB 대상 그룹에 등록된다.

모듈은 이 Gallery 서비스에서만 쓰므로 `core/modules` 안에 둔다. 여러 프로젝트가 함께 쓰는 모듈이 생기면 그때 `infra/modules` 로 분리한다.

---

## 2. 내 환경에 맞게 바꿀 값

저장소를 fork하거나 복사했다면, 배포 전에 아래 자리 표시를 자신의 값으로 바꾼다. 각 파일에는 주석으로 원래 형태(`# bucket = ...{UNIQUE-S3BUCKET-PREFIX}`)가 남아 있다.

### ① S3 버킷 이름 — `{UNIQUE-S3BUCKET-PREFIX}`

S3 버킷 이름은 **전 세계 모든 AWS 계정에서 고유**해야 한다. 다른 수강생과 겹치지 않는 값(예: GitHub 계정 이름)으로 바꾼다.

| 파일 | 버킷 | 용도 |
|------|------|------|
| `infra/bootstrap/locals.tf` | `…-tfstate-{UNIQUE-S3BUCKET-PREFIX}` | state 버킷을 **생성** |
| `infra/global/providers.tf` | 같은 이름 | global의 state 저장 위치 |
| `infra/core/providers.tf` | 같은 이름 | core의 state 저장 위치 |
| `infra/core/modules/platform/locals.tf` | `…-app-{UNIQUE-S3BUCKET-PREFIX}` | Gallery 업로드 이미지 버킷 |

> ⚠️ 위 세 파일(bootstrap · global · core providers)의 state 버킷 이름은 **반드시 같아야** 한다. 하나라도 다르면 `terraform init` 이 버킷을 찾지 못한다.

### ② GitHub 계정 — `{GITHUB_ACCOUNT_NAME}` · `{GITHUB_ACCOUNT_ID}`

| 파일 | 값 | 용도 |
|------|------|------|
| `infra/global/locals.tf` | `owner` (이름), `owner_id` (숫자 ID) | CI 역할이 신뢰할 GitHub 계정 |
| `infra/core/modules/workload/templates/user_data.sh.tpl` | clone 주소의 계정 이름 | EC2가 앱 소스를 받아 올 저장소 |
| `.github/CODEOWNERS` | `@계정 이름` | 인프라 변경의 리뷰어 |

계정 이름과 숫자 ID는 다음 명령으로 확인한다.

```bash
# {GITHUB_ACCOUNT_NAME}@{GITHUB_ACCOUNT_ID}
$ gh api users/{GITHUB_ACCOUNT_NAME} --jq '"\(.login)@\(.id)"'

# 저장소까지: {GITHUB_ACCOUNT_NAME}@{GITHUB_ACCOUNT_ID}/{REPO_NAME}@{REPO_ID}
$ gh api repos/{GITHUB_ACCOUNT_NAME}/gallery-ec2 --jq '"\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"'
```

> 💡 **숫자 ID가 필요한 이유**
> 2026-07-15 이후 생성된 GitHub 저장소는 OIDC 토큰의 `sub` 에 계정 · 저장소의 숫자 ID가 함께 들어간다(`repo:{이름}@{ID}/{저장소}@{ID}:...`). 이름은 바뀌거나 다른 사람이 다시 쓸 수 있지만 숫자 ID는 바뀌지 않는다. 그래서 CI 역할의 신뢰 조건에 숫자 ID를 넣는다.

### ③ 저장소 공개 설정

EC2의 `user_data` 가 인증 없이 이 저장소를 clone해 `app/` 을 빌드한다. 그래서 저장소는 **Public** 이어야 한다.

---

## 3. 배포 순서

**반드시 ① bootstrap → ② global → ③ core 순서로 배포한다.** 뒤 단계가 앞 단계의 결과(버킷, 역할)를 사용한다.

> ① bootstrap · ② global은 `gallery-eks` 와 공용이다. 다른 저장소에서 이미 생성했으면 건너뛰고 ③ core부터 배포한다.

모든 명령은 AWS 자격 증명이 설정된 로컬 터미널에서 실행한다. `tf` 는 `terraform` 의 별칭이다.

### ① bootstrap — state 버킷 (로컬, 처음 한 번)

```bash
$ cd infra/bootstrap
$ tf init
$ tf apply
```

- bootstrap의 state는 로컬 파일(`infra/bootstrap/terraform.tfstate`)로 남는다. `.gitignore` 로 커밋되지 않으므로 **지우지 않게 주의**한다. 이 파일이 없으면 Terraform으로 버킷을 관리할 수 없다(버킷 자체는 그대로 있다).
- 버킷 이름이 이미 사용 중이라는 오류(`BucketAlreadyExists`)가 나면 `{UNIQUE-S3BUCKET-PREFIX}` 를 다른 값으로 바꾼다.

### ② global — OIDC provider · CI 역할 (로컬, 처음 한 번)

```bash
$ cd infra/global
$ tf init
$ tf apply
$ tf output iamrole
```

출력된 역할 ARN을 GitHub에 등록한다(4장).

- **같은 계정에 OIDC provider는 하나만** 만들 수 있다(같은 URL 기준). 이미 다른 실습에서 `token.actions.githubusercontent.com` provider를 만들었다면 `EntityAlreadyExists` 오류가 난다. 그때는 기존 provider를 import하거나 data source로 조회하도록 바꾼다.
- 이 역할은 실습 편의를 위해 `AdministratorAccess` 이고, 계정의 모든 저장소를 신뢰한다. 실무에서는 저장소 · 브랜치 · 환경으로 범위를 좁히고 권한을 줄인다.

### ③ core — Gallery 인프라 (처음에는 로컬, 이후 CI)

처음 한 번은 로컬에서 배포해 구성을 확인해도 되고, 바로 CI(5장)로 배포해도 된다. 로컬에서 배포할 때는 환경마다 **init과 apply를 짝으로** 실행한다.

**dev**

```bash
$ cd infra/core
$ tf init -backend-config="env.dev.backend.hcl" -reconfigure
$ tf apply -input=false -var-file="env.dev.tfvars" -auto-approve
```

**prod**

```bash
$ tf init -backend-config="env.prod.backend.hcl" -reconfigure
$ tf apply -input=false -var-file="env.prod.tfvars" -auto-approve
```

| 옵션 | 의미 |
|------|------|
| `-backend-config="env.{env}.backend.hcl"` | 이 환경의 state 위치(`core/{env}/terraform.tfstate`)를 지정한다 |
| `-reconfigure` | 같은 디렉터리에서 다른 환경으로 바꿀 때 필요하다. 이전 환경의 backend 설정을 버리고 새로 읽는다 |
| `-var-file="env.{env}.tfvars"` | 이 환경의 값(인스턴스 타입 · 개수)을 적용한다. `terraform.tfvars` 는 자동으로 함께 읽힌다 |

> ⚠️ **init과 var-file의 환경을 반드시 맞춘다.** dev state로 init한 뒤 `env.prod.tfvars` 로 apply하면, dev 인프라가 prod 값으로 바뀐다. 환경을 바꿀 때는 항상 `init -reconfigure` 부터 다시 한다.

배포가 끝나면 ALB 주소로 접속을 확인한다. 인스턴스가 앱을 빌드하는 데 몇 분이 걸리므로, 대상 그룹이 healthy가 될 때까지 기다린다.

```bash
$ tf output platform_lb
```

---

## 4. GitHub 설정

| 위치 | 설정 | 값 |
|------|------|------|
| Settings > Secrets and variables > Actions > **Repository secrets** | `AWS_IAMROLE_ARN` | ② global의 역할 ARN. review(plan)가 사용한다 |
| Settings > Environments > **dev** | Environment secret `AWS_IAMROLE_ARN` | 같은 ARN. 보호 규칙 없음 |
| Settings > Environments > **prod** | Environment secret `AWS_IAMROLE_ARN` | 같은 ARN |
| 〃 | Required reviewers | 본인 계정. prod 배포 전에 승인한다 |
| 〃 | Deployment branches | `main` 만 허용 |
| Settings > Branches > **main** | Require a pull request before merging | 승인 인원 0명(혼자 쓰는 저장소는 본인 PR을 승인할 수 없다) |
| 〃 | Require status checks to pass | `quality-gate`, `plan (dev)`, `plan (prod)` |
| 〃 | Do not allow bypassing the above settings | 저장소 소유자도 규칙을 따르게 한다 |

> 💡 **Repository secret과 Environment secret을 둘 다 등록하는 이유**
> Environment secret은 `environment:` 를 지정한 job만 읽을 수 있다. review의 plan job은 environment 없이 실행되므로 Repository secret을 읽고, deploy의 apply job은 Environment secret을 읽는다.

> 💡 **필수 검사에 `plan` 이 아니라 `plan (dev)` · `plan (prod)` 를 선택하는 이유**
> plan job은 matrix(dev · prod)로 실행되어 `plan (dev)` · `plan (prod)` 두 검사가 생긴다. 검사 목록에 보이는 `plan` 은 앞 job이 실패해 건너뛴 기록이다. `plan` 을 필수로 지정하면 정상 PR에서는 그 검사가 생기지 않아 병합이 막힌다.

---

## 5. CI/CD 흐름

```text
브랜치 작업 → PR 생성 ─▶ infra.core.review
                         ├─ quality-gate : fmt · validate · tflint · 보안 검사
                         └─ plan (dev) · plan (prod) : 결과를 PR 댓글로 게시
             PR 병합 ─▶ infra.core.deploy
                         ├─ apply-dev  : 바로 적용
                         └─ apply-prod : 승인 대기 → Review deployments에서 승인 → 적용
```

- 두 워크플로는 `infra/core/**` 가 바뀔 때만 실행된다. README만 바꾼 PR에서는 실행되지 않는다.
- ① bootstrap · ② global은 CI 대상이 아니다. 바꿀 때는 로컬에서 apply한다.
- prod 승인을 거절하면 dev에만 반영된 상태로 끝난다. 수정 PR을 다시 병합하면 dev부터 다시 진행된다.

### 앱 새 버전 배포

`app/` 을 수정해 병합해도 자동으로 배포되지 않는다. EC2는 기동할 때만 소스를 받아 빌드하기 때문이다. 새 버전을 배포하려면 `infra/core/terraform.tfvars` 의 `infra_asg_deploy_version` 을 올리는 PR을 만든다.

```hcl
infra_asg_deploy_version = "1.0.2"
```

버전이 바뀌면 ASG의 `DeployVersion` 태그가 바뀌고, ASG가 인스턴스를 하나씩 새로 띄워 교체(instance refresh)한다. 새 인스턴스가 healthy가 된 뒤 이전 인스턴스를 내리므로 서비스가 중단되지 않는다.

---

## 6. 자주 만나는 문제

| 증상 | 원인 | 해결 |
|------|------|------|
| OIDC 단계에서 `Not authorized to perform sts:AssumeRoleWithWebIdentity` | 역할의 신뢰 조건(`sub`)이 토큰과 맞지 않는다. 대개 숫자 ID 형식을 빠뜨린 경우다 | `infra/global/locals.tf` 의 `owner` · `owner_id` 를 확인하고 global을 다시 apply한다 |
| OIDC 단계에서 `role-to-assume` 이 비어 있다는 오류 | Secret이 없거나, Environment secret만 있다 | 4장의 Repository secret을 등록한다 |
| tflint가 하위 모듈에서 `required_version` 경고로 실패 | 모듈에 버전 선언이 없다 | 각 모듈의 `versions.tf` 를 확인한다 |
| tflint `API rate limit exceeded` | 플러그인을 받을 때 GitHub API 호출 한도를 넘었다 | 워크플로에서 `GITHUB_TOKEN` 을 넘긴다(이미 적용됨). 로컬은 `GITHUB_TOKEN=$(gh auth token) tflint --init` |
| 배포는 성공했는데 대상 그룹이 unhealthy, 인스턴스가 계속 교체됨 | `user_data` 가 중간에 실패했다 | EC2 콘솔 > 인스턴스 > **Actions > Monitor and troubleshoot > Get system log** 에서 cloud-init 오류를 확인한다 |
| `user_data` 로그에 `unbound variable` | DB 비밀번호의 `$` 를 bash가 변수로 해석했다 | `platform/locals.tf` 의 `override_special` 에서 `$` · `%` 를 뺀다(이미 적용됨) |
| `Error acquiring the state lock` | 다른 plan · apply가 실행 중이거나 비정상 종료되어 잠금이 남았다 | 실행 중인 작업이 없는지 확인한 뒤 `tf force-unlock {LOCK_ID}` |

---

## 7. 정리 (삭제) 순서

**배포의 역순(③ → ② → ①)으로 삭제한다.** NAT Gateway · RDS · ALB는 시간 단위로 과금되므로 실습을 마치면 ③부터 지운다.

```bash
# ③ core (환경마다)
$ cd infra/core
$ tf init -backend-config="env.dev.backend.hcl" -reconfigure
$ tf destroy -var-file="env.dev.tfvars" -auto-approve
$ tf init -backend-config="env.prod.backend.hcl" -reconfigure
$ tf destroy -var-file="env.prod.tfvars" -auto-approve

# ② global (gallery-eks의 core도 삭제한 뒤에만. 두 저장소가 이 OIDC provider · 역할을 공용으로 사용한다)
$ cd ../global
$ tf destroy

# ① bootstrap (마지막, gallery-eks까지 모든 state를 지운 뒤)
$ cd ../bootstrap
$ tf destroy
```

- ③만 지우고 ① · ②를 남겨 두면, 다음 실습에서 ③만 다시 배포할 수 있다. 버킷과 역할은 과금이 거의 없다.
- ① bootstrap 버킷은 버전 관리가 켜져 있어서, 안에 state 파일이나 이전 버전이 남아 있으면 삭제에 실패한다. 콘솔에서 버킷을 **Empty** 한 뒤 다시 destroy한다.
- Gallery 업로드 버킷(`…-app-…`)은 `force_destroy = true` 라서 이미지가 남아 있어도 삭제된다.
- DB 비밀번호 Secret은 즉시 삭제(`recovery_window_in_days = 0`)되므로, 같은 이름으로 바로 다시 배포할 수 있다.

---

## 8. 앞으로 개선할 것

- [ ] CI 역할 분리: plan용(읽기 전용, PR) · apply용(Environment) 역할
- [ ] CI 역할의 신뢰 범위를 이 저장소로 한정 (이전 실습 저장소 이전 후)
- [ ] deploy에서 plan을 먼저 보여 주고 승인 후 그 plan을 apply
- [ ] DB 비밀번호를 `user_data` 인자 대신 Secrets Manager에서 조회
