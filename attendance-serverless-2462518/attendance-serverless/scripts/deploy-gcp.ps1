# Run from repository root after Terraform storage apply. Uses existing gcloud login.
param([Parameter(Mandatory=$true)][string]$Project)
$ErrorActionPreference = 'Stop'
function Check { if ($LASTEXITCODE -ne 0) { throw 'Cloud command failed; stop and inspect the error.' } }
function TfOut($Name) { $v = terraform -chdir=terraform output -raw $Name; Check; return $v }
$inputBucket = TfOut 'gcp_input'
$outputBucket = TfOut 'gcp_output'
$function = TfOut 'function_name'
$runtimeId = "$function-runtime"
$triggerId = "$function-trigger"
$runtime = "$runtimeId@$Project.iam.gserviceaccount.com"
$trigger = "$triggerId@$Project.iam.gserviceaccount.com"
$region = 'asia-south1'
# Use a fresh assignment-only project to avoid changing shared IAM resources.
gcloud services enable run.googleapis.com cloudfunctions.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com eventarc.googleapis.com pubsub.googleapis.com storage.googleapis.com logging.googleapis.com --project=$Project; Check
# Create the service agents before granting their roles.
$storageAgent = gcloud storage service-agent --project=$Project; Check
gcloud iam service-accounts create $runtimeId --display-name='Attendance runtime' --project=$Project; Check
gcloud iam service-accounts create $triggerId --display-name='Attendance event trigger' --project=$Project; Check
gcloud storage buckets add-iam-policy-binding "gs://$inputBucket" --member="serviceAccount:$runtime" --role=roles/storage.objectViewer; Check
gcloud storage buckets add-iam-policy-binding "gs://$outputBucket" --member="serviceAccount:$runtime" --role=roles/storage.objectCreator; Check
gcloud projects add-iam-policy-binding $Project --member="serviceAccount:$storageAgent" --role=roles/pubsub.publisher --condition=None; Check
gcloud projects add-iam-policy-binding $Project --member="serviceAccount:$trigger" --role=roles/eventarc.eventReceiver --condition=None; Check
# Project-wide invoker is used only for the dedicated trigger in an assignment-only project.
gcloud projects add-iam-policy-binding $Project --member="serviceAccount:$trigger" --role=roles/run.invoker --condition=None; Check
# IAM propagation can take time; pause before deploying.
Start-Sleep -Seconds 30
gcloud functions deploy $function --gen2 --project=$Project --region=$region --runtime=python312 --source=gcp --entry-point=attendance_handler --service-account=$runtime --trigger-service-account=$trigger --trigger-location=$region --trigger-bucket=$inputBucket --set-env-vars="INPUT_BUCKET=$inputBucket,OUTPUT_BUCKET=$outputBucket" --memory=256Mi --timeout=30s --min-instances=0 --max-instances=2 --no-allow-unauthenticated; Check
# Narrow invocation permission to this specific backing Cloud Run service.
$serviceFull = gcloud functions describe $function --gen2 --region=$region --project=$Project --format='value(serviceConfig.service)'; Check
$service = ($serviceFull -split '/')[-1]
gcloud run services add-iam-policy-binding $service --region=$region --project=$Project --member="serviceAccount:$trigger" --role=roles/run.invoker; Check
gcloud projects remove-iam-policy-binding $Project --member="serviceAccount:$trigger" --role=roles/run.invoker --condition=None; Check
Write-Host 'Deployment commands completed. Verify trigger status before uploading.'
