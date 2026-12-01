# Event-Driven Serverless Attendance Processing
**Monishraj S | 2462518 | B.Tech CSE (IoT)**

Two independent, private Mumbai-region storage pipelines implement the same CSV-to-JSON logic. AWS S3 -> Lambda -> S3; Google Cloud Storage -> Eventarc -> Cloud Run function -> Cloud Storage. No VMs or databases are required.

**Status:** Python core locally tested (five tests pass). Cloud provisioning, end-to-end tests, screenshots, timings and cleanup must be performed in your authenticated accounts. This repository does not claim those steps were run. Use only synthetic sample data.

## 1. Prerequisites (Windows PowerShell)
Install Terraform, AWS CLI v2, Google Cloud CLI and Python 3.12+ from their official sites. Open PowerShell in the repository root. Check `terraform -version`, `aws --version`, `gcloud --version` and `python --version`. Stay on AWS Free plan and Google Cloud Free Trial; enable MFA on both accounts. In AWS Budgets set a USD 1 alert; in Google Cloud Billing set a INR 100 alert. Alerts are not hard spending caps. Do not upgrade accounts or enable paid resources to bypass restrictions. Use a dedicated AWS IAM user with deployment permissions (not root) and a fresh GCP assignment-only project. Never share keys or commit credentials.

```powershell
aws configure
aws sts get-caller-identity
$Project = 'YOUR_ACTUAL_GCP_PROJECT_ID'
gcloud auth login
gcloud config set project $Project
gcloud auth application-default login
gcloud auth application-default set-quota-project $Project
gcloud services enable run.googleapis.com cloudfunctions.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com eventarc.googleapis.com pubsub.googleapis.com storage.googleapis.com logging.googleapis.com --project=$Project
Copy-Item terraform/terraform.tfvars.example terraform/terraform.tfvars
notepad terraform/terraform.tfvars
```
Replace `REPLACE_WITH_YOUR_PROJECT_ID` in the file with your actual project ID; save. Keep register number 2462518 or change if necessary. Optional suffix must be short and lowercase. If IAM redirects to AWS account setup, finish Free plan account activation first; if a required service is blocked by your plan, do not upgrade without instructor approval. Stop on any CLI error. For new GCP projects check trial billing is linked and build account permissions are available.

## 2. Part A: storage
```powershell
terraform -chdir=terraform init
terraform -chdir=terraform validate
terraform -chdir=terraform plan
terraform -chdir=terraform apply
terraform -chdir=terraform output
```
Review the plan and type `yes` only when the changes are expected. Default configuration creates four buckets plus AWS bucket security/version/lifecycle configuration resources. Terraform uses both providers. Capture Terraform plan and S3 bucket list (Mumbai), and Cloud Storage bucket list (asia-south1). Output buckets use versioning; input objects expire after seven days; public access is blocked. GCP soft delete is disabled on these lab buckets to avoid retention costs. AWS and GCP names differ by suffix to make the cloud obvious.

## 3. Part B: AWS function
```powershell
terraform -chdir=terraform plan -var='deploy_aws_function=true'
terraform -chdir=terraform apply -var='deploy_aws_function=true'
$AwsIn = terraform -chdir=terraform output -raw aws_input
$AwsOut = terraform -chdir=terraform output -raw aws_output
$Fn = terraform -chdir=terraform output -raw function_name
aws s3 cp samples/valid.csv "s3://$AwsIn/valid.csv" --region ap-south-1
aws s3 ls "s3://$AwsOut/" --region ap-south-1
aws logs tail "/aws/lambda/$Fn" --since 10m --region ap-south-1
```
The role trusts Lambda. Its inline policy gives GetObject on the input prefix, PutObject on the output prefix, and CreateLogStream/PutLogEvents on the pre-created function log group only. `aws_lambda_permission` gives S3 permission to invoke Lambda only from this bucket/account, distinct from execution permissions. No CSV extension event filter is set so the non-CSV rejection can be logged. Capture IAM role policy, S3 output JSON, and CloudWatch log entry (`PROCESSED`). Wait for asynchronous delivery and refresh if needed.

## 4. Part C: Google Cloud function
```powershell
$Project = 'YOUR_ACTUAL_GCP_PROJECT_ID'
# Read scripts/deploy-gcp.ps1 first; run in your assignment-only project.
powershell -ExecutionPolicy Bypass -File scripts/deploy-gcp.ps1 -Project $Project
$GcpIn = terraform -chdir=terraform output -raw gcp_input
$GcpOut = terraform -chdir=terraform output -raw gcp_output
$Fn = terraform -chdir=terraform output -raw function_name
gcloud functions describe $Fn --gen2 --region=asia-south1 --project=$Project
gcloud eventarc triggers list --location=asia-south1 --project=$Project
gcloud storage cp samples/valid.csv "gs://$GcpIn/valid.csv"
gcloud storage ls "gs://$GcpOut/"
gcloud functions logs read $Fn --gen2 --region=asia-south1 --project=$Project --limit=20
```
The runtime account receives only bucket-specific Storage Object Viewer and Storage Object Creator. A separate trigger identity receives Eventarc Event Receiver and Cloud Run Invoker (temporarily project-wide for deployment, then narrowed to the backing service). The Cloud Storage service agent needs Pub/Sub Publisher to send events to Eventarc. The trigger is object finalized and the service runs as the runtime account. If using the console instead, select Cloud Run functions (2nd gen), Python 3.12, region asia-south1, entry point attendance_handler, both source files and requirements.txt; choose Cloud Storage finalized event, input bucket, dedicated trigger identity, and both environment variables. Accept required Eventarc role grants and record the actual roles shown. CLI grants are explicit rather than a console prompt. Capture IAM bindings, trigger, output JSON and Cloud Logging entry.

If deployment fails: inspect the exact error before rerunning (the create-account commands are one-time; existing accounts can be reused by skipping those two lines). New Eventarc service agents and IAM grants may take several minutes to propagate. If Cloud Build reports permissions errors, identify the actual build identity in Cloud Build and follow Google's build-process guide to grant required build permissions to that identity, NOT the runtime service account. If the deployment is already created but the service-level IAM command fails, do not remove project-level invoker until service-level invoker is verified. Never make the service public. Confirm Eventarc trigger readiness before testing.

## 5. Part D: test and observe
```powershell
python -m unittest discover -s tests -v
aws s3 cp samples/missing_column.csv "s3://$AwsIn/missing_column.csv" --region ap-south-1
aws s3 cp samples/not_csv.txt "s3://$AwsIn/not_csv.txt" --region ap-south-1
gcloud storage cp samples/missing_column.csv "gs://$GcpIn/missing_column.csv"
gcloud storage cp samples/not_csv.txt "gs://$GcpIn/not_csv.txt"
```
Expected: valid produces `valid.csv-<UTC timestamp>.json`; missing column and TXT are logged as `SKIPPED` and produce no summary. Sample expected JSON is in `samples/expected_summary.json`. Upload valid.csv again after the first summary appears to demonstrate distinct names. Read logs using the commands above. Input versioning is not enabled; do not overwrite an input until its previous event has finished processing. Event delivery is at least once, so a retry may create another summary (not overwrite it); this assignment is not exactly-once processing.

After all earlier events complete, leave both functions idle for at least 20 minutes. Run the following commands in pairs without an intentional gap between trials on the same cloud:
```powershell
powershell -ExecutionPolicy Bypass -File scripts/measure.ps1 -Cloud aws -Trial idle
powershell -ExecutionPolicy Bypass -File scripts/measure.ps1 -Cloud aws -Trial immediate
powershell -ExecutionPolicy Bypass -File scripts/measure.ps1 -Cloud gcp -Trial idle
powershell -ExecutionPolicy Bypass -File scripts/measure.ps1 -Cloud gcp -Trial immediate
```
The script records upload-command start to output observation, including CLI/upload overhead and polling. `AfterUploadMs` also records elapsed time from the upload command's return; report the definition used consistently. Idle does not guarantee a cold start. Check Lambda `Init Duration` and Cloud Run startup logs. A reused instance can avoid initialization. Never test an actual recursive trigger: a same-bucket output can cause repeated events, invocations and costs. Separate buckets and validation prevent this.

## 6. Part E: comparison
AWS uses direct S3 notification plus Lambda resource permission. GCP uses Eventarc/Pub/Sub and separate identities. CloudWatch and Cloud Logging support centralized log search. Lambda event functions bill requests and memory-duration; Cloud Run functions bill CPU/memory time and applicable requests; storage, logging, build/artifact and event transport can also cost money. Free credits are not guaranteed protection from spending. Continuous multi-hour GPU model training is a poor fit for short event functions due to runtime and resource limits.

## 7. Part F: cleanup (after capturing test evidence)
Delete the GCP function before storage; AWS function, role, log group and notification are removed by applying with deployment disabled. Only delete assignment resources in your own project. The following removes the service-level invoker with the service and removes the project Eventarc grant, then removes the dedicated accounts. Do not remove a pre-existing shared service-agent grant.
```powershell
gcloud functions delete $Fn --gen2 --region=asia-south1 --project=$Project
$Trigger = "$Fn-trigger@$Project.iam.gserviceaccount.com"
$Runtime = "$Fn-runtime@$Project.iam.gserviceaccount.com"
gcloud projects remove-iam-policy-binding $Project --member="serviceAccount:$Trigger" --role=roles/eventarc.eventReceiver --condition=None
gcloud iam service-accounts delete $Trigger --project=$Project
gcloud iam service-accounts delete $Runtime --project=$Project
terraform -chdir=terraform apply -var='deploy_aws_function=false'
terraform -chdir=terraform destroy
```
The first destroy should fail for buckets that contain objects or versions; empty buckets may already be deleted. Check the actual output. To match assignment instructions and prevent re-creating empty buckets before destroy, review the apply plan carefully. Set `force_destroy = true` in `terraform/terraform.tfvars`, then:
```powershell
terraform -chdir=terraform plan
terraform -chdir=terraform apply
terraform -chdir=terraform destroy
terraform -chdir=terraform state list
```
`force_destroy` permits removal of stored objects and versions; this is destructive. The apply after partial destroy can recreate already-deleted empty resources, and the final destroy should remove them again. Check both cloud consoles for remaining assignment buckets, functions, and trigger. GCP deployments can create additional source/staging buckets, Artifact Registry images and a managed trigger/Pub/Sub topic: inspect `gcloud storage buckets list --project=$Project`, `gcloud artifacts repositories list --project=$Project`, and `gcloud eventarc triggers list --location=asia-south1 --project=$Project`. Remove only lab-owned leftovers after verifying ownership; in an exclusive disposable assignment project, deleting the entire project after screenshots is the safest final cleanup. Check billing dashboards. Capture cleanup screenshots before deleting the project; do not claim no resources remain until checked.

## 8. Git submission
Review files for secrets. Do not commit Terraform state, credentials, local tfvars, or deployment archives. Create an empty private GitHub repository (share with faculty if needed) and run:
```powershell
git init
git add .
git status
git commit -m 'Event-driven attendance processing on AWS and GCP'
git branch -M main
git remote add origin https://github.com/YOUR_USERNAME/YOUR_REPOSITORY.git
git push -u origin main
```
Submit repository URL and completed 6–8 page PDF with actual screenshots and timing. The supplied report draft has clearly marked evidence slots.

## Official references
- https://docs.aws.amazon.com/lambda/latest/dg/with-s3.html
- https://docs.aws.amazon.com/lambda/latest/dg/lambda-permissions.html
- https://docs.cloud.google.com/eventarc/standard/docs/functions/roles-permissions
- https://docs.cloud.google.com/functions/docs/building
- https://aws.amazon.com/lambda/pricing/
- https://cloud.google.com/run/pricing
