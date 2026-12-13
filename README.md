# Cloud Study Planner

A serverless multi-cloud web application developed for the
Cloud Computing Term Project, December 2026.

## 1. Project Overview

Cloud Study Planner allows students to organize study tasks,
track their progress and securely store course documents.

The application demonstrates communication between Google Cloud
and Amazon Web Services, using Microsoft Entra ID for authentication.

### Features

- Microsoft account authentication
- Create, list, complete and delete study tasks
- Study progress dashboard
- Upload PDF and TXT documents up to 2 MB
- Automatic document metadata processing
- Secure document downloads
- Optional Google Analytics integration

## 2. Architecture

```mermaid
flowchart TD
    U[User Browser]
    E[Microsoft Entra ID]
    GA[Google Analytics 4]
    GH[GitHub Actions]

    subgraph GCP[Google Cloud - Belgium]
        CR[Cloud Run - React and Express]
        AR[Artifact Registry]
        GCS[Cloud Storage - Terraform State]
    end

    subgraph AWS[Amazon Web Services - Stockholm]
        API[API Gateway]
        BE[Lambda - Python Backend]
        DB[(DynamoDB)]
        S3[Private S3 Bucket]
        LP[Lambda - Upload Processor]
        SM[Secrets Manager]
        CW[CloudWatch Logs]
    end

    U -->|Microsoft Sign-in| E
    E -->|Access Token| U
    U -->|HTTPS| CR
    U -->|Optional Custom Events| GA
    CR -->|HTTPS Reverse Proxy| API
    API --> BE
    BE -->|Validate JWT| E
    BE -->|CRUD Operations| DB
    BE -->|Upload and Download| S3
    BE -->|Retrieve HMAC Key| SM
    S3 -->|ObjectCreated Event| LP
    LP -->|Update File Metadata| DB
    BE --> CW
    LP --> CW
    GH -->|OIDC - AWS IAM| AWS
    GH -->|OIDC - Workload Identity Federation| GCP
    GH -->|Build and Push| AR
    AR -->|Container Image| CR
    GH -->|Terraform Remote State| GCS
```

## 3. Cloud Components

| Component | Technology | Provider |
|---|---|---|
| Frontend | React and Vite | Google Cloud |
| Web hosting | Cloud Run | Google Cloud |
| Reverse proxy | Express.js | Google Cloud |
| Container registry | Artifact Registry | Google Cloud |
| Initial container builds | Cloud Build | Google Cloud |
| Backend | Python 3.12 Lambda | AWS |
| API | HTTP API Gateway | AWS |
| Database | DynamoDB | AWS |
| Object storage | Private S3 bucket | AWS |
| Event-driven processing | S3-triggered Lambda | AWS |
| Secrets | Secrets Manager | AWS |
| Logging | CloudWatch | AWS |
| Authentication | Microsoft Entra ID | Microsoft |
| Analytics | Google Analytics 4 | Google |
| Infrastructure | Terraform | AWS and GCP |
| Remote state | Cloud Storage | Google Cloud |
| CI/CD | GitHub Actions with OIDC | GitHub |

## 4. Architecture Decisions

Google Cloud Run hosts the frontend and an Express reverse proxy.
Cloud Run scales to zero when the application is idle.

The Express server forwards API requests to AWS API Gateway over
HTTPS. This establishes direct server-to-server communication
between the two cloud providers.

AWS Lambda provides a serverless backend without maintaining
virtual machines. DynamoDB stores study tasks and document
metadata. S3 stores uploaded files privately.

When a document is uploaded, an S3 ObjectCreated event triggers
a separate Lambda function. The function processes file metadata
and updates the document status in DynamoDB to PROCESSED.

Terraform provisions the cloud infrastructure, while Google Cloud
Storage provides persistent remote state with object versioning
and state locking.

## 5. Authentication and Security

Microsoft Entra ID provides OAuth 2.0 and OpenID Connect
authentication through the Microsoft Authentication Library (MSAL).

The Python backend validates:

- JWT signature using Microsoft's public signing keys
- Token expiration and validity period
- Token issuer and tenant
- API audience
- Authorized frontend application
- Required access_as_user scope

User data is isolated using a pseudonymous user identifier derived
with HMAC-SHA256.

The HMAC key is stored in AWS Secrets Manager and retrieved at
runtime. Terraform ephemeral and write-only arguments are used
to avoid storing the secret value in Terraform state.

Additional security controls:

- S3 public access is blocked.
- S3 objects use server-side encryption.
- Downloads use presigned URLs valid for 60 seconds.
- GitHub Actions uses short-lived OIDC credentials.
- Pull request and deployment identities are separated.
- IAM permissions are restricted to required operations.
- Sensitive local files, Terraform plans and state files are excluded
  from Git.
- Protected API endpoints reject unauthenticated requests with HTTP 401.

No permanent cloud access keys are required by the CI/CD workflow.

## 6. Repository Structure

```text
cloud-study-planner/
├── .github/
│   └── workflows/
│       └── ci-cd.yml
├── backend/
│   ├── auth.py
│   ├── handler.py
│   ├── requirements.txt
│   └── build.sh
├── frontend/
│   ├── src/
│   ├── Dockerfile
│   ├── cloudbuild.yaml
│   ├── server.js
│   └── package.json
├── functions/
│   └── upload_processor/
│       └── handler.py
├── infra/
│   ├── bootstrap/
│   ├── aws/
│   ├── gcp/
│   ├── ci-aws/
│   └── ci-gcp/
├── docs/
├── .gitignore
└── README.md
```

## 7. Deployment

### Prerequisites

- Terraform 1.11 or later
- AWS CLI
- Google Cloud CLI
- Python 3.12
- Node.js 22 or compatible version
- Git and GitHub CLI
- AWS and Google Cloud accounts
- Microsoft Entra ID app registrations
- Google Analytics 4 web property

### Authenticate

```bash
aws login --region eu-north-1
gcloud auth login
gcloud auth application-default login
gcloud config set project project-6d9deaa4-3e6d-4dc4-924
gh auth login
```

The repository contains project-specific cloud identifiers.
For deployment to a different account, update the project IDs,
bucket names, Entra application IDs, GA4 measurement ID and
GitHub OIDC repository identifiers accordingly.

### Terraform Bootstrap

The bootstrap stack creates the private GCS bucket used for
Terraform remote state.

For an existing environment:

```bash
terraform -chdir=infra/bootstrap init
terraform -chdir=infra/bootstrap state list
```

For a completely new environment, initialize and apply the
bootstrap stack using local state first. Then configure the GCS
backend and migrate the local state using:

```bash
terraform -chdir=infra/bootstrap init -migrate-state
```

### Deploy AWS

```bash
bash backend/build.sh
terraform -chdir=infra/aws init
terraform -chdir=infra/aws validate
terraform -chdir=infra/aws plan
terraform -chdir=infra/aws apply
```

This provisions DynamoDB, S3, Secrets Manager, Lambda functions,
IAM roles, CloudWatch log groups and API Gateway.

### Prepare Google Cloud

On the initial deployment, provision the Google Cloud APIs,
Artifact Registry repository, build bucket and build service
account before deploying Cloud Run.

```bash
terraform -chdir=infra/gcp init

terraform -chdir=infra/gcp apply \
  -target=google_artifact_registry_repository.frontend \
  -target=google_storage_bucket.build \
  -target=google_service_account.build \
  -target=google_artifact_registry_repository_iam_member.build_writer \
  -target=google_storage_bucket_iam_member.build_reader \
  -target=google_project_iam_member.build_logs
```

### Build the Frontend Container

```bash
IMAGE="$(terraform -chdir=infra/gcp output -raw artifact_registry)/frontend:manual-v1"

BUILD_SA="$(terraform -chdir=infra/gcp output -raw build_service_account)"

BUILD_BUCKET="$(terraform -chdir=infra/gcp output -raw build_bucket)"

gcloud builds submit frontend \
  --region=europe-west1 \
  --config=frontend/cloudbuild.yaml \
  --service-account="projects/project-6d9deaa4-3e6d-4dc4-924/serviceAccounts/$BUILD_SA" \
  --gcs-source-staging-dir="gs://$BUILD_BUCKET/source" \
  --substitutions="_IMAGE=$IMAGE" \
  --suppress-logs

export TF_VAR_frontend_image="$(gcloud artifacts docker images describe "$IMAGE" \
  --format='value(image_summary.fully_qualified_digest)')"
```

### Deploy Cloud Run

```bash
terraform -chdir=infra/gcp plan
terraform -chdir=infra/gcp apply
terraform -chdir=infra/gcp output -raw frontend_url
```

Add the resulting Cloud Run URL to the SPA redirect URIs in
Microsoft Entra ID.

### Configure CI/CD Federation

After the initial application infrastructure is deployed:

```bash
terraform -chdir=infra/ci-aws init
terraform -chdir=infra/ci-aws apply

terraform -chdir=infra/ci-gcp init
terraform -chdir=infra/ci-gcp apply
```

Subsequent application deployments are automated through GitHub
Actions.

## 8. CI/CD Pipeline

The GitHub Actions workflow supports two execution paths.

### Pull Requests

- Python syntax checks
- Backend dependency packaging
- React build
- Terraform formatting and validation
- AWS authentication through OIDC
- Google Cloud authentication through Workload Identity Federation
- AWS Terraform plan
- Google Cloud Terraform plan

### Merge to Main

- Application build and validation
- AWS Terraform plan and apply
- Frontend container build
- Push image to Artifact Registry
- Google Cloud Terraform plan and apply
- Multi-cloud smoke tests

The CI/CD identities can update existing application resources.
Administrative IAM changes and initial infrastructure bootstrap
are performed separately through authorized Terraform sessions.

Pull request plans use read-only identities and disable state
locking because those identities cannot write lock objects.
Deployment operations retain state locking.

### Verified Pipeline Runs

- [Successful Pull Request Plan - Run #4](https://github.com/AlpTekinKahveci/cloud-study-planner/actions/runs/49121056775)
- [Successful Main Deployment - Run #5](https://github.com/AlpTekinKahveci/cloud-study-planner/actions/runs/49129068111)

### Successful CI/CD Execution

![Successful CI/CD Pipelines](docs/cicd-success.png)

## 9. Google Analytics 4

Analytics collection is optional and disabled by default.

The user can enable analytics from the application dashboard.

| Custom Event | Trigger |
|---|---|
| study_task_created | A study task is created |
| study_task_completed | A task is marked complete |
| upload_note | A document is uploaded |

All three custom events were successfully observed in the GA4
Realtime report during testing.

Task contents, document names, account names and access tokens
are not intentionally included in custom event parameters.

### Realtime Analytics Evidence

![GA4 Realtime Custom Events](docs/ga4-realtime.png)

## 10. Testing and Verification

| Test | Result |
|---|---|
| Microsoft account sign-in | Passed |
| Backend access token validation | Passed |
| Unauthenticated API request | HTTP 401 |
| Backend health endpoint | HTTP 200 |
| Create study task | Passed |
| Complete study task | Passed |
| DynamoDB persistence | Passed |
| Upload document to S3 | Passed |
| S3-triggered Lambda processing | Passed |
| Secure document download | Passed |
| Google Cloud to AWS communication | Passed |
| GA4 custom events | Passed |
| Pull request Terraform plans | Passed |
| Automatic deployment on main | Passed |

The following commands can verify the deployed application's
cross-cloud communication:

```bash
URL="$(terraform -chdir=infra/gcp output -raw frontend_url)"

curl -i "$URL/api/health"
curl -i "$URL/api/tasks"
```

The health endpoint should return HTTP 200.
The protected tasks endpoint should return HTTP 401 without
a valid access token.

## 11. Cost Management

Budget alerts were configured before deploying the application
infrastructure.

| Cloud Provider | Monthly Budget Alert |
|---|---:|
| AWS | USD 5 |
| Google Cloud | TRY 250 |

Estimated costs for short-duration demonstration usage:

| Service Group | Estimated Cost (USD) |
|---|---:|
| AWS Lambda and API Gateway | 0.00 - 0.50 |
| DynamoDB and S3 | 0.00 - 0.50 |
| Secrets Manager and CloudWatch | 0.00 - 0.50 |
| Cloud Run | 0.00 - 0.50 |
| Artifact Registry and Cloud Build | 0.00 - 1.00 |
| Google Cloud Storage | 0.00 - 0.50 |
| Entra ID and GA4 | 0.00 |
| GitHub Actions | 0.00 within included quota |
| **Estimated Total** | **0.00 - 3.50** |

These are planning estimates for a small, short-lived deployment,
not measured charges. Actual costs depend on usage, free-tier
eligibility and available promotional credits.

The Google Cloud environment uses the Free Trial credit.
The application avoids virtual machines, Kubernetes clusters,
NAT gateways and other expensive always-on infrastructure.

Budget alerts notify users but do not automatically stop spending.

### Actual Cost Evidence

### AWS Cost Explorer

Reported cost as of December 13, 2026: **USD 0.00**

![AWS Cost Overview](docs/aws-cost.png)

![AWS Cost Breakdown](docs/aws-cost-detail.png)

### Google Cloud Billing

Reported cost as of December 13, 2026: **TRY 0.00**

Remaining free trial credit: **TRY 15,203.20**

![Google Cloud Billing](docs/gcp-cost.png)

Billing data may be delayed. These screenshots represent
the reported costs at the time of documentation, not final charges.

## 12. Manual Configuration

The following operations were performed outside Terraform and
are documented as required by the assignment:

| Manual Operation | Justification |
|---|---|
| Cloud account registration | Account and billing verification |
| Google Cloud project creation | Initial project created during free trial registration |
| AWS and GCP budget alerts | Required before infrastructure provisioning |
| Microsoft Entra ID app registrations | External identity provider setup |
| Entra API scopes and redirect URIs | Application authentication configuration |
| GA4 account, property and data stream | Analytics account configuration |
| GitHub repository creation | Source control and CI/CD bootstrap |
| Initial container builds | Application artifact creation using Cloud Build |

The AWS and Google Cloud application infrastructure, remote
state bucket and CI/CD federation resources are managed through
Terraform.

## 13. Cleanup

After recording the demo and completing the final deployment,
the cloud infrastructure should be destroyed to avoid unnecessary
charges.

The CI/CD workflows must not be running during cleanup.

Destroy the stacks in dependency order:

1. Google Cloud CI/CD federation
2. AWS CI/CD federation
3. Google Cloud application infrastructure
4. AWS application infrastructure
5. Terraform state bootstrap infrastructure

The remote state bucket must be handled last, after backing up
the state and migrating the bootstrap stack to local state.
Versioned state objects must be handled before deleting the bucket.

Verify the billing dashboards and remaining resources after
cleanup.

## 14. Project Links

- [Live Application](https://cloud-study-planner-zrzdoaadxq-ew.a.run.app)
- [GitHub Repository](https://github.com/AlpTekinKahveci/cloud-study-planner)
- [CI/CD Workflow Runs](https://github.com/AlpTekinKahveci/cloud-study-planner/actions)

The live application URL will become unavailable after the
planned infrastructure cleanup.

## 15. Demo Video

[Watch the Cloud Study Planner Demo Video](https://youtu.be/hBQZwFKsZ20)

## 16. Project Contribution

**Alp Tekin Kahveci**

- Multi-cloud architecture and service integration
- Frontend and backend implementation
- Terraform infrastructure provisioning
- Microsoft Entra ID authentication configuration
- Google Analytics integration
- GitHub Actions and OIDC configuration
- Deployment, testing and troubleshooting
- Documentation and project demonstration

Development and troubleshooting were supported by AI-assisted
coding guidance.

## 17. Future Improvements

- Automated unit and integration tests
- Direct presigned file uploads for larger documents
- Document content extraction
- Improved task filtering and scheduling
- Enhanced monitoring and application alerts
- More granular infrastructure deployment permissions

---

Cloud Computing Term Project | December 2026
