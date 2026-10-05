<#
.SYNOPSIS
  Sets the Content Understanding resource-level default model deployments
  (PATCH {endpoint}/contentunderstanding/defaults) using the Azure CLI session.

.DESCRIPTION
  Standalone use (any Windows machine with private access to the Foundry
  account, e.g. a jump box in the VNet):

    az login
    .\Set-ContentUnderstandingDefaults.ps1 -AccountName <foundry-account-name> -SubscriptionId <subscription-id>

  Before calling the service, the script checks (management plane) that every
  mapped deployment exists on the account and suggests the right
  -*Deployment parameters if they don't. -SubscriptionId also makes the token
  come from the resource's tenant.

  When run by Terraform, CU_DEFAULTS_URL / CU_DEFAULTS_BODY / CU_MAX_ATTEMPTS /
  CU_RETRY_SECONDS environment variables take precedence over the parameters.
  Linux runners (including Terraform Enterprise agents) use Set-ContentUnderstandingDefaults.sh.

.EXAMPLE
  .\Set-ContentUnderstandingDefaults.ps1 -AccountName "<your-foundry-account>" -SubscriptionId "<your-subscription-id>"

.EXAMPLE
  # Existing deployment names that differ from the model names
  .\Set-ContentUnderstandingDefaults.ps1 -AccountName "<your-foundry-account>" -SubscriptionId "<your-subscription-id>" `
    -CompletionDeployment gpt-4.1_ms
#>
[CmdletBinding()]
param(
  [string]$AccountName,
  [string]$Endpoint,
  [string]$CompletionModel = "gpt-4.1",
  [string]$CompletionDeployment,
  [string]$CompletionMiniModel = "gpt-4.1-mini",
  [string]$CompletionMiniDeployment,
  [string]$EmbeddingModel = "text-embedding-3-large",
  [string]$EmbeddingDeployment,
  [string]$ApiVersion = "2025-11-01",
  # Used for the deployment pre-check and to get a token from the resource's tenant
  # (defaults to the current az subscription / tenant).
  [string]$SubscriptionId,
  [string]$TenantId,
  [int]$MaxAttempts = 10,
  [int]$RetrySeconds = 30
)

function Get-ErrorBody($err) {
  if ($err.ErrorDetails -and $err.ErrorDetails.Message) { return $err.ErrorDetails.Message }
  # Windows PowerShell 5.1 leaves the error body in the response stream.
  $r = $err.Exception.Response
  if ($r -and $r.PSObject.Methods['GetResponseStream']) {
    try {
      $s = $r.GetResponseStream()
      if ($s.CanSeek) { $s.Position = 0 }
      $text = (New-Object IO.StreamReader($s)).ReadToEnd()
      if ($text) { return $text }
    }
    catch { }
  }
  $err.Exception.Message
}

if ($env:CU_MAX_ATTEMPTS) { $MaxAttempts = [int]$env:CU_MAX_ATTEMPTS }
if ($env:CU_RETRY_SECONDS) { $RetrySeconds = [int]$env:CU_RETRY_SECONDS }

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
  Write-Error "Azure CLI (az) is required. Install it and run 'az login'."
  exit 1
}

$url = $env:CU_DEFAULTS_URL
if (-not $url) {
  if ($AccountName) { $Endpoint = "https://$AccountName.services.ai.azure.com/" }
  if (-not $Endpoint) {
    Write-Error "Pass -AccountName or -Endpoint (or set CU_DEFAULTS_URL)."
    exit 2
  }
  $url = "$($Endpoint.TrimEnd('/'))/contentunderstanding/defaults?api-version=$ApiVersion"
}

$body = $env:CU_DEFAULTS_BODY
if (-not $body) {
  if (-not $CompletionDeployment) { $CompletionDeployment = $CompletionModel }
  if (-not $CompletionMiniDeployment) { $CompletionMiniDeployment = $CompletionMiniModel }
  if (-not $EmbeddingDeployment) { $EmbeddingDeployment = $EmbeddingModel }

  $map = [ordered]@{}
  $map[$CompletionModel] = $CompletionDeployment
  $map[$CompletionMiniModel] = $CompletionMiniDeployment
  $map[$EmbeddingModel] = $EmbeddingDeployment
  $map["prebuilt-analyzer-completion"] = $CompletionDeployment
  $map["prebuilt-analyzer-completion-mini"] = $CompletionMiniDeployment
  $map["prebuilt-analyzer-embedding"] = $EmbeddingDeployment
  $body = @{ modelDeployments = $map } | ConvertTo-Json -Compress
}

# Warn early if the endpoint resolves publicly (private DNS not in use on this machine).
$cuHost = ([Uri]$url).Host
try {
  $ip = [System.Net.Dns]::GetHostAddresses($cuHost) | Where-Object AddressFamily -eq 'InterNetwork' | Select-Object -First 1
  if ($ip -and $ip.IPAddressToString -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|127\.)') {
    Write-Host "$cuHost resolves to private IP $ip."
  }
  elseif ($ip) {
    Write-Warning "$cuHost resolves to public IP $ip; public access is disabled, so expect HTTP 403. Check private DNS."
  }
}
catch {
  Write-Warning "$cuHost does not resolve from this machine."
}

# Pre-check (management plane): every deployment in the mapping must exist on the account.
$accountLookup = $cuHost.Split('.')[0]
$subArgs = if ($SubscriptionId) { @('--subscription', $SubscriptionId) } else { @() }
$acct = az cognitiveservices account list @subArgs --only-show-errors `
  --query "[?name=='$accountLookup' || properties.customSubDomainName=='$accountLookup'] | [0].{name:name, rg:resourceGroup}" -o json 2>$null | ConvertFrom-Json
if ($LASTEXITCODE -eq 0 -and $acct) {
  # ForEach-Object unrolls the JSON array (Windows PowerShell 5.1 emits it as a single object).
  $deployments = @(az cognitiveservices account deployment list @subArgs -g $acct.rg -n $acct.name --only-show-errors `
      --query "[].{name:name, model:properties.model.name}" -o json 2>$null | ConvertFrom-Json | ForEach-Object { $_ })
  if ($LASTEXITCODE -eq 0) {
    $deploymentNames = @($deployments | ForEach-Object { $_.name })
    $missing = @(($body | ConvertFrom-Json).modelDeployments.PSObject.Properties |
        Where-Object { $deploymentNames -notcontains $_.Value } | ForEach-Object { $_.Value } | Select-Object -Unique)
    if ($missing.Count -gt 0) {
      Write-Host "Deployment(s) not found on '$($acct.name)': $($missing -join ', ')"
      Write-Host "Existing deployments:"
      $deployments | ForEach-Object { Write-Host "  $($_.name)  (model $($_.model))" }
      if (-not $env:CU_DEFAULTS_BODY) {
        $fix = @()
        foreach ($role in @(
            @{ Param = 'CompletionDeployment'; Model = $CompletionModel; Deployment = $CompletionDeployment },
            @{ Param = 'CompletionMiniDeployment'; Model = $CompletionMiniModel; Deployment = $CompletionMiniDeployment },
            @{ Param = 'EmbeddingDeployment'; Model = $EmbeddingModel; Deployment = $EmbeddingDeployment })) {
          if ($deploymentNames -notcontains $role.Deployment) {
            $candidate = $deployments | Where-Object { $_.model -eq $role.Model } | Select-Object -First 1
            if ($candidate) { $fix += "-$($role.Param) $($candidate.name)" }
            else { Write-Host "No deployment of model '$($role.Model)' exists; deploy it first or choose another model." }
          }
        }
        if ($fix.Count -gt 0) {
          $subHint = if ($SubscriptionId) { " -SubscriptionId $SubscriptionId" } else { '' }
          Write-Host "Re-run with: $($MyInvocation.InvocationName) -AccountName $accountLookup$subHint $($fix -join ' ')"
        }
      }
      Write-Error "Content Understanding defaults must point to existing deployments."
      exit 1
    }
    Write-Host "All mapped deployments exist on '$($acct.name)'."
  }
}
else {
  Write-Host "Skipping deployment pre-check: account '$accountLookup' not found in the current az subscription (pass -SubscriptionId)."
}

Write-Host "PATCH $url"
Write-Host "Body: $body"

# Token must come from the resource's tenant.
$tokenArgs = if ($SubscriptionId) { @('--subscription', $SubscriptionId) } elseif ($TenantId) { @('--tenant', $TenantId) } else { @() }

for ($i = 1; $i -le $MaxAttempts; $i++) {
  # Token fetched every attempt so RBAC changes and expiry are picked up.
  $token = az account get-access-token @tokenArgs --resource "https://cognitiveservices.azure.com" --query accessToken --output tsv
  if ($LASTEXITCODE -ne 0 -or -not $token) {
    Write-Host "Attempt $i/$MaxAttempts`: could not get an access token. Run 'az login' (and 'az account set' to the right tenant)."
  }
  else {
    try {
      $resp = Invoke-RestMethod -Method Patch -Uri $url -Body ([Text.Encoding]::UTF8.GetBytes($body)) `
        -ContentType "application/merge-patch+json" -Headers @{ Authorization = "Bearer $token" }
      Write-Host "Content Understanding defaults set:"
      $resp | ConvertTo-Json -Depth 5 | Write-Host
      exit 0
    }
    catch {
      $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
      $detail = Get-ErrorBody $_
      Write-Host "Attempt $i/$MaxAttempts`: HTTP $(if ($status) { $status } else { 'n/a' }): $detail"
      if ($detail -match 'does not match resource tenant') {
        Write-Host "The token is from the wrong tenant. Re-run with -SubscriptionId <resource subscription> or -TenantId <resource tenant>, or 'az login --tenant <resource tenant>'."
      }
      # Retry only what can heal on its own: network/DNS, RBAC propagation, throttling, server errors.
      if ($status -and $status -notin 401, 403, 408, 429 -and $status -lt 500) {
        Write-Error "Content Understanding rejected the request (HTTP $status); not retrying."
        exit 1
      }
    }
  }
  if ($i -lt $MaxAttempts) { Start-Sleep -Seconds $RetrySeconds }
}

Write-Error "Failed to set Content Understanding defaults after $MaxAttempts attempts."
exit 1
