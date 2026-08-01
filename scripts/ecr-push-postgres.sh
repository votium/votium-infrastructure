#!/usr/bin/env bash
set -euo pipefail

ENV="${ENV:-development}"
REGION="${REGION:-us-east-2}"
POSTGRES_VERSION="${POSTGRES_VERSION:-17}"
PROFILE="${AWS_PROFILE:-default}"

ACCOUNT_ID="$(aws sts get-caller-identity --profile "${PROFILE}" --query Account --output text)"
ECR_URI="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"
REPO_NAME="votium-${ENV}-postgres"
SOURCE_IMAGE="postgres:${POSTGRES_VERSION}"
TARGET_IMAGE="${ECR_URI}/${REPO_NAME}:${POSTGRES_VERSION}"

echo "Pulling upstream image ${SOURCE_IMAGE}..."
docker pull "${SOURCE_IMAGE}"

echo "Authenticating to ECR at ${ECR_URI}..."
aws ecr get-login-password --region "${REGION}" --profile "${PROFILE}" \
  | docker login --username AWS --password-stdin "${ECR_URI}"

echo "Tagging ${TARGET_IMAGE}..."
docker tag "${SOURCE_IMAGE}" "${TARGET_IMAGE}"

echo "Pushing ${TARGET_IMAGE}..."
docker push "${TARGET_IMAGE}"

echo "PostgreSQL image pushed: ${TARGET_IMAGE}"
