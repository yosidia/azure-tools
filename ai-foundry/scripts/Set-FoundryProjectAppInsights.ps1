<#
.SYNOPSIS
  Connects an Azure Application Insights resource to one or all Foundry projects.

.DESCRIPTION
  Creates/updates the project-level AppInsights connection used by Microsoft
  Foundry server-side agent tracing. When -ProjectName is omitted, the script
  discovers and updates every project under the Foundry account.

  Model deployments are covered by account-level Foundry diagnostic settings;
  this script only handles project tracing for prompt, hosted, workflow, or
  custom agents.

.EXAMPLE
  # Connect one project
  ./Set-FoundryProjectAppInsights.ps1 `
    -SubscriptionId "<your-subscription-id>" `
    -ResourceGroup "<your-foundry-resource-group>" `
    -AccountName "<your-foundry-account>" `
    -ProjectName "<your-project>" `
    -AppInsightsResourceId "/subscriptions/<subscription>/resourceGroups/<rg>/providers/Microsoft.Insights/components/<appi-name>"

.EXAMPLE
  # Connect every project in the account
  ./Set-FoundryProjectAppInsights.ps1 `
    -SubscriptionId "<your-subscription-id>" `
    -ResourceGroup "<your-foundry-resource-group>" `
    -AccountName "<your-foundry-account>" `
    -AppInsightsName "<your-appi-name>"
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = "Medium")]
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$ResourceGroup,
    [Parameter(Mandatory)][string]$AccountName,
    [string]$ProjectName,
    [string]$AppInsightsResourceId,
    [string]$AppInsightsName,
    [string]$AppInsightsResourceGroup,
    [string]$ConnectionName,
    [string]$ApiVersion = "2025-06-01"
)

$ErrorActionPreference = "Stop"

if (-not $AppInsightsResourceId -and -not $AppInsightsName) {
    throw "Provide either AppInsightsResourceId or AppInsightsName."
}
if ($AppInsightsResourceId -and $AppInsightsName) {
    throw "Provide AppInsightsResourceId or AppInsightsName, not both."
}

function Resolve-AppInsights([string]$ResourceId, [string]$Name, [string]$AppRg) {
    if ($ResourceId) {
        $match = [regex]::Match(
            $ResourceId,
            '^/subscriptions/([^/]+)/resourceGroups/([^/]+)/providers/Microsoft\.Insights/components/([^/]+)$',
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
        if (-not $match.Success) {
            throw "AppInsightsResourceId is not a valid Microsoft.Insights/components resource ID."
        }
        return @{
            Id              = $ResourceId
            Name            = $match.Groups[3].Value
            ResourceGroup   = $match.Groups[2].Value
            SubscriptionId  = $match.Groups[1].Value
        }
    }

    $rg = if ($AppRg) { $AppRg } else { $ResourceGroup }
    $id = "/subscriptions/$SubscriptionId/resourceGroups/$rg/providers/Microsoft.Insights/components/$Name"
    return @{
        Id             = $id
        Name           = $Name
        ResourceGroup  = $rg
        SubscriptionId = $SubscriptionId
    }
}

$appi = Resolve-AppInsights $AppInsightsResourceId $AppInsightsName $AppInsightsResourceGroup
$appiUrl = "https://management.azure.com$($appi.Id)?api-version=2020-02-02"
$appiComponent = az rest --method get --url $appiUrl --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or -not $appiComponent) {
    throw "Could not resolve Application Insights '$($appi.Name)'."
}
$appiId = if ($appiComponent.id) { $appiComponent.id } else { $appi.Id }
$location = if ($appiComponent.location) { $appiComponent.location } else { az monitor app-insights component show --ids $appiId --query location -o tsv }
$connectionString = "$($appiComponent.properties.ConnectionString)"
if (-not $connectionString) {
    throw "Application Insights '$($appi.Name)' did not return a connection string."
}

$accountUrl = "https://management.azure.com/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroup/providers/Microsoft.CognitiveServices/accounts/$AccountName"

if ($ProjectName) {
    $projects = @([pscustomobject]@{ name = $ProjectName })
}
else {
    $listUrl = "$accountUrl/projects?api-version=$ApiVersion"
    $list = az rest --method get --url $listUrl --output json | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0) {
        throw "Could not list projects under Foundry account '$AccountName'."
    }
    $projects = @($list.value)
    if ($projects.Count -eq 0) {
        Write-Warning "No Foundry projects found under '$AccountName'."
        return
    }
}

$bodyPath = New-TemporaryFile
try {
    foreach ($project in $projects) {
        $name = "$($project.name)"
        $baseConnectionName = if ($ConnectionName) { $ConnectionName } else { "appinsights-$name" }
        $normalizedConnectionName = ($baseConnectionName.ToLowerInvariant() -replace '[^a-z0-9-]', '-').Trim('-')
        if (-not $normalizedConnectionName) {
            $normalizedConnectionName = "appinsights"
        }
        if ($normalizedConnectionName.Length > 64) {
            $normalizedConnectionName = $normalizedConnectionName.Substring(0, 64).Trim('-')
        }

        $connectionUrl = "$accountUrl/projects/$name/connections/$normalizedConnectionName`?api-version=$ApiVersion"
        $body = @{
            name = $normalizedConnectionName
            properties = @{
                category = "AppInsights"
                target   = $appiId
                authType = "ApiKey"
                credentials = @{
                    key = $connectionString
                }
                metadata = @{
                    ApiType    = "Azure"
                    ResourceId = $appiId
                    location   = $location
                }
            }
        }

        $body | ConvertTo-Json -Depth 8 | Set-Content -Path $bodyPath -Encoding utf8

        if ($PSCmdlet.ShouldProcess("Foundry project '$name'", "Connect Application Insights '$($appi.Name)'")) {
            az rest --method put --url $connectionUrl --body "@$bodyPath" --output none
            if ($LASTEXITCODE -ne 0) {
                throw "Failed to connect Application Insights to Foundry project '$name'."
            }
            Write-Host "Connected Application Insights '$($appi.Name)' to project '$name' as '$normalizedConnectionName'."
        }
    }
}
finally {
    Remove-Item $bodyPath -ErrorAction SilentlyContinue
}
