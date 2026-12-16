#!/bin/bash
# Runs once, by itself, when the new server starts for the first time.
# It does what you did by hand on Days 1 and 2: get the code, build the image,
# run it. It also starts a database, which ClaimDesk did not have until now.
# Takes about 4 to 6 minutes.
set -eu

echo "ClaimDesk step 1 of 4: install Docker and Git"
export DEBIAN_FRONTEND=noninteractive
# Try up to 5 times: a new server may still be busy with its own updates.
for try in 1 2 3 4 5; do
  apt-get update -q && apt-get -o DPkg::Lock::Timeout=600 install -y -q docker.io docker-buildx git && break
  sleep 15
done

echo "ClaimDesk step 2 of 4: get the code and build the image"
git clone --depth 1 --branch "${app_version}" https://github.com/ayushrajsd/k-square-learner-repo /opt/fde
docker build -t claimdesk /opt/fde/claims-app

echo "ClaimDesk step 3 of 4: start the database"
# A random password, made on the server. Nobody sees it or types it.
DB_PASSWORD=$(openssl rand -hex 16)
docker network create claims-net
# No -p here: the database has no port open to the outside.
docker run -d --name claims-db --network claims-net --restart always \
  -e POSTGRES_USER=claims -e POSTGRES_DB=claims -e POSTGRES_PASSWORD="$DB_PASSWORD" \
  postgres:16-alpine

echo "ClaimDesk step 4 of 4: start the app"
# DATABASE_URL tells the app where its database is: user, password, name, port.
# If the database is still starting, Docker simply starts the app again.
docker run -d --name claimdesk --network claims-net --restart always -p 80:8000 \
  -e APP_ENV="${app_env}" \
  -e DATABASE_URL="postgresql://claims:$DB_PASSWORD@claims-db:5432/claims" \
  claimdesk

echo "ClaimDesk is ready"
