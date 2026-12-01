#!/usr/bin/env bash
# Usage :
#   ./scripts/bootstrap.sh backend
#   ./scripts/bootstrap.sh ci <github-user>/<repo> <email-alertes>
set -euo pipefail
LOCATION="${LOCATION:-spaincentral}"
SUB=$(az account show --query id -o tsv)

case "${1:-}" in
backend)
  [ -f ~/.ssh/azure_vpn ] || ssh-keygen -t ed25519 -f ~/.ssh/azure_vpn -N ""
  mkdir -p keys && cp ~/.ssh/azure_vpn.pub keys/
  SA="sttfstate$RANDOM"
  az group create -n rg-tfstate -l "$LOCATION" -o none
  az storage account create -n "$SA" -g rg-tfstate -l "$LOCATION" \
    --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false -o none
  az storage container create -n tfstate --account-name "$SA" -o none
  cat > backend.tf <<EOF
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "$SA"
    container_name       = "tfstate"
    key                  = "vpn.tfstate"
  }
}
EOF
  echo "OK. Lance maintenant : terraform init && terraform apply"
  ;;
ci)
  REPO_FULL="${2:?github-user/repo}"; EMAIL="${3:?email}"
  OWNER="${REPO_FULL%%/*}"; NAME="${REPO_FULL##*/}"
  TENANT=$(az account show --query tenantId -o tsv)
  OWNER_ID=$(gh api "users/$OWNER" --jq .id)
  REPO_ID=$(gh api "repos/$REPO_FULL" --jq .id)
  PREFIX="repo:$OWNER@$OWNER_ID/$NAME@$REPO_ID"

  APP_ID=$(az ad app create --display-name "gh-$NAME" --query appId -o tsv)
  az ad sp create --id "$APP_ID" -o none; sleep 30
  for RG in rg-vpn-tf rg-tfstate; do
    az role assignment create --assignee "$APP_ID" --role Contributor \
      --scope "/subscriptions/$SUB/resourceGroups/$RG" -o none
  done
  for pair in "gh-main:ref:refs/heads/main" "gh-pr:pull_request"; do
    N="${pair%%:*}"; S="${pair#*:}"
    az ad app federated-credential create --id "$APP_ID" --parameters \
      "{\"name\":\"$N\",\"issuer\":\"https://token.actions.githubusercontent.com\",\"subject\":\"$PREFIX:$S\",\"audiences\":[\"api://AzureADTokenExchange\"]}" -o none
  done

  gh secret set AZURE_CLIENT_ID        -R "$REPO_FULL" --body "$APP_ID"
  gh secret set AZURE_TENANT_ID        -R "$REPO_FULL" --body "$TENANT"
  gh secret set AZURE_SUBSCRIPTION_ID  -R "$REPO_FULL" --body "$SUB"
  gh secret set ALERT_EMAIL            -R "$REPO_FULL" --body "$EMAIL"
  gh secret set SSH_PRIVATE_KEY        -R "$REPO_FULL" < ~/.ssh/azure_vpn
  gh secret set GRAFANA_ADMIN_PASSWORD -R "$REPO_FULL" --body "$(openssl rand -base64 18 | tr -dc 'A-Za-z0-9' | head -c 20)"
  echo "CI configuree. Fais un push sur main."
  ;;
*) echo "usage: $0 backend | ci <user/repo> <email>"; exit 1;;
esac
