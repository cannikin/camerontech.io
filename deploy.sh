#!/usr/bin/env bash
# Deploy the camerontech.io homepage and pages to S3 and refresh CloudFront.
#
#   ./deploy.sh --dry-run   show what would change
#   ./deploy.sh             upload and invalidate
#
# The bucket also holds /retire/, which is deployed from the retire-planner
# repo. It is excluded here, so this script never uploads to or deletes it.
set -euo pipefail

BUCKET="camerontech.io"
DISTRIBUTION_ID="E1QLHTQ4CRVSF0"
ENV_FILE=".env.deploy"
DRY_RUN=false

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    *) echo "Usage: $0 [--dry-run]" >&2; exit 1 ;;
  esac
done

cd "$(dirname "$0")"

# .env.deploy (gitignored) sets AWS_PROFILE to the personal AWS account.
if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi
echo "Using AWS profile: ${AWS_PROFILE:-default}"

SYNC_ARGS=(
  --delete
  --exclude "retire/*"
  --exclude ".git/*"
  --exclude ".gitignore"
  --exclude ".env.deploy"
  --exclude "deploy.sh"
  --exclude "CLAUDE.md"
  --exclude "*.DS_Store"
)

echo "Deploying ./ -> s3://${BUCKET}/ (excluding retire/)"
if $DRY_RUN; then
  aws s3 sync . "s3://${BUCKET}/" "${SYNC_ARGS[@]}" --dryrun
  echo
  echo "Dry run complete. Nothing uploaded, nothing invalidated."
  exit 0
fi

aws s3 sync . "s3://${BUCKET}/" "${SYNC_ARGS[@]}"

# Re-upload pages and stylesheets with Cache-Control: no-cache so browsers
# always check for a newer copy (without it they guess, and can keep a stale
# file for months).
echo "Setting Cache-Control: no-cache on HTML and CSS..."
aws s3 cp . "s3://${BUCKET}/" --recursive --only-show-errors \
  --exclude "*" --include "*.html" --include "*.css" \
  --exclude "retire/*" --exclude ".git/*" \
  --cache-control "no-cache"

echo "Creating CloudFront invalidation on ${DISTRIBUTION_ID}..."
aws cloudfront create-invalidation \
  --distribution-id "$DISTRIBUTION_ID" \
  --paths "/" "/index.html" "/images/*" "/stylesheets/*" "/console-box/*" "/pumpkin-snatch/*" "/matt-40/*" \
  --query 'Invalidation.[Id,Status]' --output text
echo "Done: https://${BUCKET}/"
