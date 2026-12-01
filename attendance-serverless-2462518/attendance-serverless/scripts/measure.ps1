# Run only after deployment and an actual 20-minute idle interval for the cold trial.
param([Parameter(Mandatory=$true)][ValidateSet('aws','gcp')][string]$Cloud,
      [Parameter(Mandatory=$true)][ValidateSet('idle','immediate')][string]$Trial)
$ErrorActionPreference = 'Stop'
$inputBucket = terraform -chdir=terraform output -raw "${Cloud}_input"
if ($LASTEXITCODE -ne 0) { throw 'Terraform output failed' }
$outputBucket = terraform -chdir=terraform output -raw "${Cloud}_output"
if ($LASTEXITCODE -ne 0) { throw 'Terraform output failed' }
$key = "$Trial-$([guid]::NewGuid().ToString('N')).csv"
$watch = [Diagnostics.Stopwatch]::StartNew()
if ($Cloud -eq 'aws') { aws s3 cp samples/valid.csv "s3://$inputBucket/$key" --region ap-south-1 }
else { gcloud storage cp samples/valid.csv "gs://$inputBucket/$key" }
if ($LASTEXITCODE -ne 0) { throw 'Upload failed' }
$uploadMs = $watch.ElapsedMilliseconds
while ($watch.Elapsed.TotalSeconds -lt 120) {
    if ($Cloud -eq 'aws') { $result = aws s3api list-objects-v2 --bucket $outputBucket --prefix "$key-" --query 'Contents[].Key' --output text --region ap-south-1 }
    else { $result = gcloud storage ls "gs://$outputBucket/$key-*" 2>$null }
    if ($LASTEXITCODE -eq 0 -and ($result -join ' ') -match '\.json') {
        $total = $watch.ElapsedMilliseconds
        [pscustomobject]@{ Cloud=$Cloud; Trial=$Trial; Input=$key; UploadToObservedMs=$total; AfterUploadMs=($total-$uploadMs); Summary=($result -join ' ') } | Tee-Object -Variable observation
        $observation | Export-Csv -Path timing-results.csv -Append -NoTypeInformation
        return
    }
    Start-Sleep -Milliseconds 500
}
throw 'No summary observed within 120 seconds. Inspect trigger and logs.'
