<#
.SYNOPSIS
  Creates a Content Understanding Studio project, the same way the
  "Create a new project" dialog in Content Understanding Studio does.

.DESCRIPTION
  Mirrors the Studio dialog fields:

    Project name   -ProjectName     (default: cu-project-<4 digits>, like Studio)
    Description    -Description
    API version    -ApiVersion      2025-11-01 (General availability) | 2026-06-01-preview
    Workflow kind  -WorkflowKind    Extract  = "Extract content and field with custom schema"
                                    Classify = "Classify and route with custom categories"
    Advanced settings:
      Foundry resource          -SubscriptionId / -ResourceGroupName / -AccountName
      Storage account           -StorageAccountName (+ -StorageResourceGroupName / -StorageSubscriptionId)
      Blob container            -StorageContainerName
      Chat completion model     -CompletionModel  (default: picked from the resource defaults, like Studio)

  and performs the same steps Studio runs on "Create":
    1. Verifies the Foundry account has a system-assigned managed identity.
    2. Grants that identity 'Storage Blob Data Contributor' on the storage account
       (if it has no blob data role yet) and creates the container if missing.
       Both are management-plane (ARM) calls.
    3. Reads the resource's Content Understanding default model deployments and
       validates / picks the chat completion model.
    4. PUT {endpoint}/contentunderstanding/labelingProjects/{new-guid}
       (data plane, needs private network access), retrying while the service
       cannot yet reach the storage account (CantAccessUserStorageException).

  NOTE: 'labelingProjects' is the API Content Understanding Studio itself uses;
  it is not part of the documented public REST reference and may change.

  Requirements:
    - Azure CLI logged in ('az login') as an identity with:
        * 'Cognitive Services User' (or higher) on the Foundry account
        * permission to create role assignments on the storage account
          (only if the Foundry identity doesn't have a blob data role yet)
    - Network line-of-sight to the Foundry private endpoint (private DNS).
    - Content Understanding default model deployments configured on the
      resource (Set-ContentUnderstandingDefaults.ps1).

.EXAMPLE
  .\New-ContentUnderstandingProject.ps1 -SubscriptionId "<your-subscription-id>" `
    -ResourceGroupName "<your-resource-group>" -AccountName "<your-foundry-account>" -StorageAccountName "<storage-account>"

.EXAMPLE
  .\New-ContentUnderstandingProject.ps1 -SubscriptionId "<your-subscription-id>" `
    -ResourceGroupName "<your-resource-group>" -AccountName "<your-foundry-account>" -StorageAccountName "<storage-account>" `
    -ProjectName invoices -Description "Invoice extraction" -WorkflowKind Extract -CompletionModel gpt-4.1

.EXAMPLE
  .\New-ContentUnderstandingProject.ps1 -SubscriptionId "<your-subscription-id>" `
    -ResourceGroupName "<your-resource-group>" -AccountName "<your-foundry-account>" -StorageAccountName "<storage-account>" `
    -ProjectName doc-router -WorkflowKind Classify
#>
[CmdletBinding(SupportsShouldProcess)]
param(
  # Project details (main dialog)
  [ValidateNotNullOrEmpty()]
  [string]$ProjectName = ('cu-project-' + (-join (1..4 | ForEach-Object { Get-Random -Minimum 0 -Maximum 10 }))),
  [string]$Description = '',
  [ValidateSet('2025-11-01', '2026-06-01-preview')]
  [string]$ApiVersion = '2025-11-01',
  [ValidateSet('Extract', 'Classify')]
  [string]$WorkflowKind = 'Extract',

  # Advanced settings: Foundry resource
  [Parameter(Mandatory)][string]$SubscriptionId,
  [Parameter(Mandatory)][string]$ResourceGroupName,
  [Parameter(Mandatory)][string]$AccountName,

  # Advanced settings: storage
  [Parameter(Mandatory)][string]$StorageAccountName,
  [string]$StorageResourceGroupName,
  [string]$StorageSubscriptionId,
  [ValidatePattern('^[a-z0-9](?!.*--)[a-z0-9-]{1,61}[a-z0-9]$')]
  [string]$StorageContainerName = 'content-understanding',

  # Advanced settings: chat completion model
  [string]$CompletionModel,

  # Data-plane endpoint override (default: the account's endpoint)
  [string]$Endpoint,

  [int]$TimeoutMinutes = 5
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

if (-not $StorageResourceGroupName) { $StorageResourceGroupName = $ResourceGroupName }
if (-not $StorageSubscriptionId) { $StorageSubscriptionId = $SubscriptionId }

# Values used by Content Understanding Studio.
$projectKinds = @{ Extract = 'mmiLabeling'; Classify = 'cuContentClassification' }
# Completion models Studio offers, in its default-selection preference order.
$completionPreference = @('gpt-5', 'gpt-5.1', 'gpt-4.1', 'gpt-5.2', 'gpt-5.4', 'gpt-5.5', 'gpt-5-mini', 'gpt-4.1-mini',
  'gpt-5.4-mini', 'gpt-5-nano', 'gpt-4.1-nano', 'gpt-4o', 'gpt-4o-mini')
$blobDataRoles = @('Storage Blob Data Contributor', 'Storage Blob Data Owner')

############################################################
# Helpers
############################################################
function Invoke-Az {
  # Runs an az command, returns parsed JSON, and throws with az's error text on failure.
  param([Parameter(Mandatory)][string[]]$Arguments, [switch]$AllowFailure)
  # Windows PowerShell 5.1 turns redirected native stderr into terminating errors under 'Stop'.
  $ErrorActionPreference = 'Continue'
  $out = & az @Arguments --only-show-errors --output json 2>&1
  $text = ($out | ForEach-Object { "$_" }) -join "`n"
  if ($LASTEXITCODE -ne 0) {
    if ($AllowFailure) { return $null }
    throw "az $($Arguments[0..1] -join ' ') failed: $text"
  }
  $json = ($out | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
  if ($json) { $json | ConvertFrom-Json } else { $null }
}

$script:token = $null
$script:tokenExpiry = [datetime]::MinValue
function Get-CuToken {
  if (-not $script:token -or (Get-Date) -ge $script:tokenExpiry) {
    $t = az account get-access-token --subscription $SubscriptionId --resource 'https://cognitiveservices.azure.com' --query accessToken --output tsv
    if ($LASTEXITCODE -ne 0 -or -not $t) {
      throw "Could not get an access token. Run 'az login' (and 'az account set' to the right tenant)."
    }
    $script:token = $t
    $script:tokenExpiry = (Get-Date).AddMinutes(30)
  }
  $script:token
}

function Invoke-Cu {
  param([Parameter(Mandatory)][string]$Method, [Parameter(Mandatory)][string]$Uri, [string]$JsonBody)
  $params = @{
    Method          = $Method
    Uri             = $Uri
    Headers         = @{ Authorization = "Bearer $(Get-CuToken)" }
    UseBasicParsing = $true
  }
  if ($JsonBody) {
    $params.Body = [Text.Encoding]::UTF8.GetBytes($JsonBody)
    $params.ContentType = 'application/json'
  }
  try {
    $resp = Invoke-WebRequest @params
    $text = [Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray())
    if ($text) { $text | ConvertFrom-Json } else { $null }
  }
  catch {
    $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 'n/a' }
    $detail = $null
    if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $detail = $_.ErrorDetails.Message }
    elseif ($_.Exception.Response -and $_.Exception.Response.PSObject.Methods['GetResponseStream']) {
      # Windows PowerShell 5.1 leaves the error body in the response stream.
      try {
        $st = $_.Exception.Response.GetResponseStream()
        if ($st.CanSeek) { $st.Position = 0 }
        $detail = (New-Object IO.StreamReader($st)).ReadToEnd()
      }
      catch { }
    }
    if (-not $detail) { $detail = $_.Exception.Message }
    $code = $null
    try {
      $e = ($detail | ConvertFrom-Json).error
      $inner = if ($e.innererror) { $e.innererror } else { $e.innerError }
      $code = $e.code
      if ($inner.code) { $code = "$code/$($inner.code)" }
    }
    catch { }
    $err = New-Object System.Exception("$Method $Uri failed: HTTP $status`: $detail")
    $err.Data['Status'] = $status
    $err.Data['Code'] = "$code"
    throw $err
  }
}

############################################################
# 1. Foundry resource (ARM)
############################################################
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw "Azure CLI (az) is required. Install it and run 'az login'." }

Write-Host "Foundry resource: $AccountName ($ResourceGroupName)"
$account = Invoke-Az @('cognitiveservices', 'account', 'show', '--subscription', $SubscriptionId, '-g', $ResourceGroupName, '-n', $AccountName)
$principalId = $account.identity.principalId
if (-not $principalId -or $account.identity.type -notmatch 'SystemAssigned') {
  throw "Foundry account '$AccountName' has no system-assigned managed identity. Content Understanding Studio requires one (https://aka.ms/content-understanding-mi); enable it on the account (Terraform: identity { type = ""SystemAssigned"" })."
}
$endpoint = if ($Endpoint) { $Endpoint.TrimEnd('/') } else { "$($account.properties.endpoint)".TrimEnd('/') }
if (-not $endpoint) { throw "Could not read the endpoint of '$AccountName'." }
$cuBase = "$endpoint/contentunderstanding"

############################################################
# 2. Storage account, RBAC and container (ARM)
############################################################
Write-Host "Storage: $StorageAccountName / $StorageContainerName"
$storage = Invoke-Az @('storage', 'account', 'show', '--subscription', $StorageSubscriptionId, '-g', $StorageResourceGroupName, '-n', $StorageAccountName)
$blobEndpoint = "$($storage.primaryEndpoints.blob)"
if (-not $blobEndpoint.EndsWith('/')) { $blobEndpoint += '/' }

if ($storage.publicNetworkAccess -eq 'Disabled') {
  Write-Warning "Storage account '$StorageAccountName' has public network access disabled. If project creation fails with CantAccessUserStorageException, the Content Understanding service cannot reach it; allow the Foundry account as a resource instance (networkRuleSet.resourceAccessRules) with 'Enabled from selected networks'."
}

$assignments = Invoke-Az @('role', 'assignment', 'list', '--subscription', $StorageSubscriptionId, '--scope', $storage.id, '--include-inherited',
  '--fill-principal-name', 'false', '--query', "[?principalId=='$principalId']")
$hasBlobRole = @($assignments | Where-Object { $blobDataRoles -contains $_.roleDefinitionName }).Count -gt 0
if ($hasBlobRole) {
  Write-Host "  Foundry identity already has a blob data role on the storage account."
}
elseif ($PSCmdlet.ShouldProcess($StorageAccountName, "Grant 'Storage Blob Data Contributor' to Foundry identity $principalId")) {
  Write-Host "  Granting 'Storage Blob Data Contributor' to the Foundry identity ($principalId)..."
  $ErrorActionPreference = 'Continue'
  $out = & az role assignment create --subscription $StorageSubscriptionId --assignee-object-id $principalId --assignee-principal-type ServicePrincipal `
    --role 'Storage Blob Data Contributor' --scope $storage.id --only-show-errors --output none 2>&1
  $ErrorActionPreference = 'Stop'
  if ($LASTEXITCODE -ne 0 -and "$out" -notmatch 'RoleAssignmentExists') {
    throw "Could not create the role assignment (you need Owner / User Access Administrator / RBAC Administrator on the storage account): $out"
  }
}

$containerArgs = @('--subscription', $StorageSubscriptionId, '-g', $StorageResourceGroupName, '--storage-account', $StorageAccountName, '-n', $StorageContainerName)
$exists = Invoke-Az (@('storage', 'container-rm', 'exists') + $containerArgs)
if ($exists.exists) {
  Write-Host "  Container '$StorageContainerName' exists."
}
elseif ($PSCmdlet.ShouldProcess("$StorageAccountName/$StorageContainerName", 'Create blob container')) {
  Write-Host "  Creating container '$StorageContainerName'..."
  [void](Invoke-Az (@('storage', 'container-rm', 'create') + $containerArgs + @('--public-access', 'off')))
}
$containerUrl = "$blobEndpoint$StorageContainerName"

############################################################
# 3. Data plane: connectivity, defaults, completion model
############################################################
$cuHost = ([Uri]$endpoint).Host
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

try {
  $defaults = Invoke-Cu -Method Get -Uri "$cuBase/defaults?api-version=$ApiVersion"
}
catch {
  if ($_.Exception.Data['Code'] -match 'DefaultsNotSet') {
    throw "Content Understanding default model deployments are not set on '$AccountName'. Run Set-ContentUnderstandingDefaults.ps1 first."
  }
  throw
}

$mapped = @{}
if ($defaults.modelDeployments) {
  foreach ($p in $defaults.modelDeployments.PSObject.Properties) { if ($p.Value) { $mapped[$p.Name] = $p.Value } }
}
$available = @($completionPreference | Where-Object { $mapped.ContainsKey($_) })
if ($available.Count -eq 0) {
  throw "No supported chat completion model is mapped in the Content Understanding defaults of '$AccountName' (supported: $($completionPreference -join ', ')). Run Set-ContentUnderstandingDefaults.ps1."
}
if ($CompletionModel) {
  if ($available -notcontains $CompletionModel) {
    throw "Chat completion model '$CompletionModel' has no default deployment on '$AccountName'. Available: $($available -join ', ')."
  }
}
else {
  $CompletionModel = $available[0]
}
Write-Host "Chat completion model: $CompletionModel (deployment '$($mapped[$CompletionModel])')"

############################################################
# 4. Create the project
############################################################
$existing = @()
try {
  $next = "$cuBase/labelingProjects?api-version=$ApiVersion"
  while ($next) {
    $page = Invoke-Cu -Method Get -Uri $next
    $existing += @($page.value)
    $next = $page.nextLink
  }
}
catch {
  Write-Warning "Could not list existing projects to check for name conflicts: $($_.Exception.Message)"
}
if (@($existing | Where-Object { $_.displayName -eq $ProjectName }).Count -gt 0) {
  throw "A project named '$ProjectName' already exists on '$AccountName'. Choose another -ProjectName."
}

$projectId = [guid]::NewGuid().ToString()
$payload = [ordered]@{
  kind           = $projectKinds[$WorkflowKind]
  displayName    = $ProjectName
  description    = $Description
  # Studio stores object-valued tags as JSON strings.
  tags           = [ordered]@{
    apiVersion = $ApiVersion
    models     = (@{ completion = $CompletionModel } | ConvertTo-Json -Compress)
  }
  storageAccount = [ordered]@{ containerUrl = $containerUrl }
}
$body = $payload | ConvertTo-Json -Depth 10 -Compress
$projectUri = "$cuBase/labelingProjects/${projectId}?api-version=$ApiVersion"

if (-not $PSCmdlet.ShouldProcess("$AccountName ($containerUrl)", "Create Content Understanding project '$ProjectName'")) {
  Write-Host "WhatIf: PUT $projectUri"
  Write-Host "WhatIf: body $body"
  return
}

Write-Host "Creating project '$ProjectName' ($WorkflowKind, API $ApiVersion)..."
# Same retry policy as Studio: the service may not see the new RBAC/container yet.
$maxAttempts = 5
for ($i = 1; $i -le $maxAttempts; $i++) {
  try {
    [void](Invoke-Cu -Method Put -Uri $projectUri -JsonBody $body)
    break
  }
  catch {
    $code = "$($_.Exception.Data['Code'])"
    if ($code -match 'CantAccessUserStorageException' -and $i -lt $maxAttempts) {
      $wait = 10 * $i
      Write-Host "  Service cannot access the storage account yet (attempt $i/$maxAttempts); retrying in $wait s..."
      Start-Sleep -Seconds $wait
      continue
    }
    if ($code -match 'CantAccessUserStorageException') {
      throw "Content Understanding cannot access '$containerUrl'. Check that the Foundry identity has 'Storage Blob Data Contributor' (RBAC can take a few minutes) and that the storage firewall allows the Foundry account. Details: $($_.Exception.Message)"
    }
    throw
  }
}

# Confirm it is visible the way Studio lists projects.
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$project = $null
while (-not $project) {
  try { $project = Invoke-Cu -Method Get -Uri $projectUri }
  catch {
    if ((Get-Date) -ge $deadline) { throw }
    Start-Sleep -Seconds 3
  }
}

Write-Host ''
Write-Host 'Project created:'
[pscustomobject]@{
  ProjectId       = $projectId
  Name            = $project.displayName
  Description     = $project.description
  WorkflowKind    = "$WorkflowKind ($($project.kind))"
  ApiVersion      = $ApiVersion
  CompletionModel = $CompletionModel
  Storage         = $containerUrl
  Resource        = $AccountName
} | Format-List | Out-String | Write-Host
Write-Host "Open https://contentunderstanding.ai.azure.com > Build > Project list (current resource: $AccountName, API version $ApiVersion)."
