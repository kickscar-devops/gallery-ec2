# gallery-ec2

Gallery 서비스를 Terraform으로 EC2(Auto Scaling Group) · ALB · RDS · S3에 배포하는 IaC 최종 구성이다. 같은 서비스를 EKS로 배포하는 구성은 `gallery-eks` 다.

```text
gallery-ec2/
├── .github/
│   ├── CODEOWNERS
│   └── workflows/
│       ├── infra-review.yml   PR: fmt · trivy · plan → PR 댓글 (paths: infra/gallery/**)
│       └── infra-deploy.yml   main 병합: Environment dev 승인 후 apply (paths: infra/gallery/**)
├── infra/
│   ├── bootstrap/             state 버킷 (한 번 생성, 삭제하지 않음)
│   ├── global/                GitHub OIDC provider · CI 역할 2개
│   └── gallery/               Gallery 환경별 root (env.{dev,prod}.backend.hcl · env.{dev,prod}.tfvars)
│       └── modules/           Gallery 전용 계층 모듈
│           ├── network/       VPC · 서브넷 · NAT
│           ├── platform/      ALB · RDS · S3
│           └── workload/      Launch Template · ASG · 인스턴스 IAM
├── app/                       gallery-spring-boot 소스
└── tools/
    └── fmt.sh
```

## 애플리케이션 배포 방식

EC2 인스턴스의 `user_data` 가 이 저장소의 `app/` 을 sparse checkout해 인스턴스에서 빌드하고 systemd 서비스로 실행한다. 컨테이너 이미지 · 레지스트리는 사용하지 않는다.

새 버전 배포는 `infra/gallery/terraform.tfvars` 의 `infra_asg_deploy_version` 을 변경하는 PR이다. 버전이 바뀌면 새 ASG가 생성되어 인스턴스가 새 코드로 기동한다. 그래서 `app/` 변경만으로는 배포되지 않고, 버전 변경 PR이 배포 시점을 정한다.

## root 구분

| root | 수명 주기 | 실행 주체 | state key |
|------|------|------|------|
| `infra/bootstrap` | 한 번 생성, 삭제하지 않음 | 사람(로컬) | `gallery-ec2/bootstrap/terraform.tfstate` (생성 후 이전) |
| `infra/global` | 환경과 무관 | 사람(로컬) | `gallery-ec2/global/terraform.tfstate` |
| `infra/gallery` | 환경마다 생성 · 삭제 | CI (plan → 승인 → apply) | `env:/{env}/gallery-ec2/terraform.tfstate` |

- root 사이 값은 data source(이름 규칙 `{namespace}-{유형}-{역할}`)로 조회한다
- root 안의 계층(network → platform → workload) 연결만 모듈 변수로 한다
- 계층 모듈은 Gallery 전용이므로 `infra/gallery/modules` 에 둔다. 여러 프로젝트가 공유하는 모듈이 생기면 그때 `infra/modules` 로 분리한다

## 처음 구성하는 순서

### 1. bootstrap (로컬)

```bash
cd infra/bootstrap
terraform init
terraform apply
```

`providers.tf` 의 `backend "s3"` 주석을 해제하고 state를 버킷으로 이전한다.

```bash
terraform init -migrate-state
```

### 2. GitHub 저장소 생성과 ID 확인

저장소는 `user_data` 가 인증 없이 clone하므로 **Public** 으로 생성한다.

```bash
gh api repos/{owner}/gallery-ec2 --jq '"\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"'
```

출력의 저장소 ID를 `infra/global/locals.tf` 의 `github.repo_id` 에 기록한다.

### 3. global (로컬)

```bash
cd infra/global
terraform init
terraform apply
terraform output iamrole
```

### 4. 저장소 설정

| 위치 | 이름 | 값 |
|------|------|------|
| Settings > Secrets and variables > Actions > Variables | `AWS_TF_PLAN_ROLE_ARN` | `iamrole["tf-plan"]` |
| 〃 | `AWS_TF_APPLY_ROLE_ARN` | `iamrole["tf-apply"]` |
| Settings > Environments | `dev` | Required reviewers 지정 |
| Settings > Branches | `main` 보호 규칙 | Require review from Code Owners |

역할 ARN은 자격 증명이 아니므로 Secret이 아닌 Variable로 저장한다.

### 5. gallery (CI)

`infra/gallery` 를 변경하는 PR을 열면 plan이 PR 댓글로 게시되고, 병합하면 Environment `dev` 승인 후 apply된다.

## OIDC 신뢰 조건

2026-07-15 이후 생성된 저장소의 토큰 `sub` 는 불변 형식(`repo:{owner}@{owner-id}/{repo}@{repo-id}:...`)이다.

| 역할 | `sub` | 권한 |
|------|------|------|
| `ci-tf-plan` | `…:pull_request` | ReadOnlyAccess + state 잠금 파일 |
| `ci-tf-apply` | `…:environment:dev` | AdministratorAccess (실습용) |

같은 URL의 OIDC provider는 계정에 하나만 생성할 수 있다. `gallery-eks` 를 같은 계정에서 구성하면 이 provider를 data source로 조회한다.

## TODO

- [ ] `infra/global/locals.tf` 의 `github.repo_id`
- [ ] `ci-tf-apply` 권한 축소
