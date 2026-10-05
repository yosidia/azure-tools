#!/bin/sh
# Sets the Content Understanding resource-level default model deployments:
#   PATCH {endpoint}/contentunderstanding/defaults
#
# POSIX sh + curl only, so it runs on stock Terraform Enterprise / HCP
# Terraform agents (no Azure CLI or jq needed).
#
# Standalone use (any Linux/macOS machine with private access to the Foundry
# account, e.g. a jump box in the VNet):
#   az login                                   # or ARM_* service principal env vars
#   sh Set-ContentUnderstandingDefaults.sh --account <foundry-account-name>
#   sh Set-ContentUnderstandingDefaults.sh --help                  # all options
#
# Terraform passes everything through the environment instead:
#   CU_DEFAULTS_URL, CU_DEFAULTS_BODY        request target and JSON body
#   CU_MAX_ATTEMPTS, CU_RETRY_SECONDS         retry policy
#   CU_AUTH_MODE                              auto | oidc | client_secret | msi | azure_cli
#   CU_TENANT_ID, CU_CLIENT_ID                from azurerm_client_config
#   CU_OIDC_TOKEN_FILE                        optional explicit federated token file
#
# Credential sources (auto mode, first match wins), mirroring the azurerm provider:
#   oidc          CU_OIDC_TOKEN_FILE, ARM_OIDC_TOKEN_FILE_PATH, AZURE_FEDERATED_TOKEN_FILE,
#                 ARM_OIDC_TOKEN, TFC_WORKLOAD_IDENTITY_TOKEN
#   client_secret ARM_CLIENT_SECRET / AZURE_CLIENT_SECRET
#   msi           ARM_USE_MSI=true or IDENTITY_ENDPOINT (App Service / ACI / Container Apps)
#   azure_cli     `az` on PATH and logged in

set -u
umask 077

usage() {
  cat <<'EOF'
Usage: Set-ContentUnderstandingDefaults.sh (--account NAME | --endpoint URL) [options]

  --account NAME                   Foundry account name / custom subdomain
  --endpoint URL                   Full endpoint, e.g. https://NAME.services.ai.azure.com/
  --completion-model NAME          default gpt-4.1
  --completion-deployment NAME     default: same as --completion-model
  --completion-mini-model NAME     default gpt-4.1-mini
  --completion-mini-deployment N   default: same as --completion-mini-model
  --embedding-model NAME           default text-embedding-3-large
  --embedding-deployment NAME      default: same as --embedding-model
  --api-version VERSION            default 2025-11-01
  --auth MODE                      auto | oidc | client_secret | msi | azure_cli (default auto)
  --max-attempts N                 default 10
  --retry-seconds N                default 30
  -h, --help
EOF
}

account=""
endpoint=""
api_version="2025-11-01"
completion_model="gpt-4.1"
completion_deployment=""
mini_model="gpt-4.1-mini"
mini_deployment=""
embedding_model="text-embedding-3-large"
embedding_deployment=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    --account | --endpoint | --api-version | --auth | --max-attempts | --retry-seconds | \
      --completion-model | --completion-deployment | --completion-mini-model | \
      --completion-mini-deployment | --embedding-model | --embedding-deployment)
      [ "$#" -ge 2 ] || { echo "ERROR: $1 requires a value." >&2; exit 2; }
      case "$1" in
        --account) account="$2" ;;
        --endpoint) endpoint="$2" ;;
        --api-version) api_version="$2" ;;
        --auth) CU_AUTH_MODE="$2" ;;
        --max-attempts) CU_MAX_ATTEMPTS="$2" ;;
        --retry-seconds) CU_RETRY_SECONDS="$2" ;;
        --completion-model) completion_model="$2" ;;
        --completion-deployment) completion_deployment="$2" ;;
        --completion-mini-model) mini_model="$2" ;;
        --completion-mini-deployment) mini_deployment="$2" ;;
        --embedding-model) embedding_model="$2" ;;
        --embedding-deployment) embedding_deployment="$2" ;;
      esac
      shift 2
      ;;
    *) echo "ERROR: unknown argument '$1'." >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "${CU_DEFAULTS_URL:-}" ]; then
  if [ -n "$account" ]; then
    endpoint="https://$account.services.ai.azure.com/"
  fi
  if [ -z "$endpoint" ]; then
    echo "ERROR: pass --account or --endpoint (or set CU_DEFAULTS_URL)." >&2
    usage >&2
    exit 2
  fi
  CU_DEFAULTS_URL="${endpoint%/}/contentunderstanding/defaults?api-version=$api_version"
fi

if [ -z "${CU_DEFAULTS_BODY:-}" ]; then
  completion_deployment="${completion_deployment:-$completion_model}"
  mini_deployment="${mini_deployment:-$mini_model}"
  embedding_deployment="${embedding_deployment:-$embedding_model}"
  for v in "$completion_model" "$completion_deployment" "$mini_model" "$mini_deployment" \
    "$embedding_model" "$embedding_deployment"; do
    case "$v" in
      "" | *[!A-Za-z0-9._-]*) echo "ERROR: invalid model/deployment name '$v'." >&2; exit 2 ;;
    esac
  done
  CU_DEFAULTS_BODY="$(printf '{"modelDeployments":{"%s":"%s","%s":"%s","%s":"%s","prebuilt-analyzer-completion":"%s","prebuilt-analyzer-completion-mini":"%s","prebuilt-analyzer-embedding":"%s"}}' \
    "$completion_model" "$completion_deployment" \
    "$mini_model" "$mini_deployment" \
    "$embedding_model" "$embedding_deployment" \
    "$completion_deployment" "$mini_deployment" "$embedding_deployment")"
fi

# Warn early if the endpoint resolves publicly (private DNS not in use on this machine).
cu_host="$(printf '%s' "$CU_DEFAULTS_URL" | sed -n 's#^https\{0,1\}://\([^/:?]*\).*#\1#p')"
if [ -n "$cu_host" ] && command -v getent >/dev/null 2>&1; then
  cu_ip="$(getent hosts "$cu_host" | awk 'NR==1 {print $1}')"
  case "$cu_ip" in
    "") echo "WARNING: $cu_host does not resolve from this machine." >&2 ;;
    10.* | 192.168.* | 172.1[6-9].* | 172.2[0-9].* | 172.3[01].* | 127.*) echo "$cu_host resolves to private IP $cu_ip." ;;
    *) echo "WARNING: $cu_host resolves to public IP $cu_ip; public access is disabled, so expect HTTP 403. Check private DNS." >&2 ;;
  esac
fi

resource="https://cognitiveservices.azure.com"
scope="${resource}/.default"
authority="${AZURE_AUTHORITY_HOST:-https://login.microsoftonline.com}"
authority="${authority%/}"
tenant_id="${CU_TENANT_ID:-${ARM_TENANT_ID:-${AZURE_TENANT_ID:-}}}"
client_id="${CU_CLIENT_ID:-${ARM_CLIENT_ID:-${AZURE_CLIENT_ID:-}}}"
max_attempts="${CU_MAX_ATTEMPTS:-10}"
retry_seconds="${CU_RETRY_SECONDS:-30}"
mode="${CU_AUTH_MODE:-auto}"

if ! command -v curl >/dev/null 2>&1; then
  echo "ERROR: curl is required to set Content Understanding defaults." >&2
  exit 1
fi

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
body_file="$work_dir/body.json"
resp_file="$work_dir/response"
secret_file="$work_dir/secret"
header_file="$work_dir/headers"
printf '%s' "$CU_DEFAULTS_BODY" > "$body_file"

oidc_assertion() {
  for f in "${CU_OIDC_TOKEN_FILE:-}" "${ARM_OIDC_TOKEN_FILE_PATH:-}" "${AZURE_FEDERATED_TOKEN_FILE:-}"; do
    if [ -n "$f" ] && [ -s "$f" ]; then
      cat "$f"
      return 0
    fi
  done
  if [ -n "${ARM_OIDC_TOKEN:-}" ]; then
    printf '%s' "$ARM_OIDC_TOKEN"
    return 0
  fi
  if [ -n "${TFC_WORKLOAD_IDENTITY_TOKEN:-}" ]; then
    printf '%s' "$TFC_WORKLOAD_IDENTITY_TOKEN"
    return 0
  fi
  return 1
}

client_secret() {
  printf '%s' "${ARM_CLIENT_SECRET:-${AZURE_CLIENT_SECRET:-}}"
}

json_field() {
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1
}

# Credentials are handed to curl via files so they never appear in the process list.
entra_token() {
  # $1 = credential form field: client_assertion | client_secret
  if [ -z "$tenant_id" ] || [ -z "$client_id" ]; then
    echo "ERROR: tenant ID and client ID are required for '$mode' authentication." >&2
    return 1
  fi
  if [ "$1" = "client_assertion" ]; then
    set -- --data-urlencode "client_assertion_type=urn:ietf:params:oauth:client-assertion-type:jwt-bearer" \
      --data-urlencode "client_assertion@$secret_file"
  else
    set -- --data-urlencode "client_secret@$secret_file"
  fi
  resp="$(curl -sS -X POST "$authority/$tenant_id/oauth2/v2.0/token" \
    --data-urlencode "grant_type=client_credentials" \
    --data-urlencode "client_id=$client_id" \
    --data-urlencode "scope=$scope" \
    "$@")" || return 1
  token="$(printf '%s' "$resp" | json_field access_token)"
  if [ -z "$token" ]; then
    echo "ERROR: token request failed: $(printf '%s' "$resp" | json_field error_description)" >&2
    return 1
  fi
  printf '%s' "$token"
}

msi_token() {
  mi_client_id="${ARM_CLIENT_ID:-${AZURE_CLIENT_ID:-}}"
  if [ -n "${IDENTITY_ENDPOINT:-}" ] && [ -n "${IDENTITY_HEADER:-}" ]; then
    printf 'X-IDENTITY-HEADER: %s\n' "$IDENTITY_HEADER" > "$header_file"
    resp="$(curl -sS --noproxy '*' -H "@$header_file" \
      "$IDENTITY_ENDPOINT?api-version=2019-08-01&resource=$resource${mi_client_id:+&client_id=$mi_client_id}")" || return 1
  else
    resp="$(curl -sS --noproxy '*' -H "Metadata: true" \
      "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=$resource${mi_client_id:+&client_id=$mi_client_id}")" || return 1
  fi
  token="$(printf '%s' "$resp" | json_field access_token)"
  if [ -z "$token" ]; then
    echo "ERROR: managed identity token request failed: $(printf '%s' "$resp" | head -c 300)" >&2
    return 1
  fi
  printf '%s' "$token"
}

get_token() {
  case "$mode" in
    oidc)
      oidc_assertion > "$secret_file" || { echo "ERROR: no federated (OIDC) token found." >&2; return 1; }
      entra_token client_assertion
      ;;
    client_secret)
      client_secret > "$secret_file"
      [ -s "$secret_file" ] || { echo "ERROR: ARM_CLIENT_SECRET / AZURE_CLIENT_SECRET is not set." >&2; return 1; }
      entra_token client_secret
      ;;
    msi)
      msi_token
      ;;
    azure_cli)
      az account get-access-token --resource "$resource" --query accessToken --output tsv
      ;;
    *)
      echo "ERROR: unsupported auth mode '$mode'." >&2
      return 1
      ;;
  esac
}

if [ "$mode" = "auto" ]; then
  if oidc_assertion >/dev/null 2>&1; then
    mode="oidc"
  elif [ -n "$(client_secret)" ]; then
    mode="client_secret"
  elif [ "${ARM_USE_MSI:-false}" = "true" ] || [ -n "${IDENTITY_ENDPOINT:-}" ]; then
    mode="msi"
  elif command -v az >/dev/null 2>&1; then
    mode="azure_cli"
  else
    echo "ERROR: no Azure credentials found (OIDC token, client secret, managed identity or Azure CLI)." >&2
    exit 1
  fi
fi
echo "Setting Content Understanding defaults using '$mode' authentication."

attempt=1
while [ "$attempt" -le "$max_attempts" ]; do
  if token="$(get_token)" && [ -n "$token" ]; then
    printf 'Authorization: Bearer %s\n' "$token" > "$header_file"
    status="$(curl -sS -o "$resp_file" -w '%{http_code}' -X PATCH \
      -H "@$header_file" \
      -H "Content-Type: application/merge-patch+json" \
      --data-binary "@$body_file" \
      "$CU_DEFAULTS_URL")" || status="000"
    case "$status" in
      2??)
        echo "Content Understanding defaults set (HTTP $status):"
        cat "$resp_file"
        echo
        exit 0
        ;;
    esac
    echo "Attempt $attempt/$max_attempts: PATCH returned HTTP $status: $(head -c 500 "$resp_file" 2>/dev/null)" >&2
    # Retry only what can heal on its own: network/DNS, RBAC propagation, throttling, server errors.
    case "$status" in
      000 | 401 | 403 | 408 | 429 | 5??) ;;
      *)
        echo "ERROR: Content Understanding rejected the request (HTTP $status); not retrying." >&2
        exit 1
        ;;
    esac
  else
    echo "Attempt $attempt/$max_attempts: could not acquire an access token ($mode)." >&2
  fi
  attempt=$((attempt + 1))
  if [ "$attempt" -le "$max_attempts" ]; then
    sleep "$retry_seconds"
  fi
done

echo "ERROR: failed to set Content Understanding defaults after $max_attempts attempts." >&2
exit 1
